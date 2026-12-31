// THE DESKTOP SURVIVES A RESTART OF THE GRAPHICS CARD (31/12/2026, real PC: a compute job hung on the card of the screens,
// the kernel restarted the card in 2.6 s, Hyprland stopped on purpose: « Cannot continue until proper GPU reset handling is
// implemented », OpenGL.cpp). This official plugin is that handling: the drawing context is made again INSIDE Hyprland's own
// object, every image on the card is filled again, and no window, program or client notices.
//
// How nothing is forgotten, by construction:
//  - NAMES. Objects of the old context keep their number. The new context first RESERVES those numbers (glGen*), so an image
//    nobody refilled is black, never someone else's, and deleting it later deletes nothing alive.
//  - WINDOWS. Drawn by the client's card: the shared buffer is still there, it is bound again. Drawn in memory: Hyprland
//    gives the client its buffer back after the copy, so the last memory of each surface is held here and copied again.
//  - THE REST (cursor, texts, backgrounds, colour table, work buffers) is what Hyprland makes again by itself once dropped.
// 🛑 Never recover in the middle of a render: beginRender() keeps references into what is dropped here.
// 🛑 If a recovery is impossible, Hyprland ends and coquille/hyprland-lancer.sh brings it back: never a black screen for ever.
// Settings: coquille/reprise.sh alone (REPRISE_CARTE, REPRISE_CARTE_ATTENTE_S), handed over by the launcher.
// Built on this PC for the Hyprland it has: hyprland-gpu-survival.sh. Loaded by hyprland.lua, before any window exists.
// Try it: `hyprctl gpu-survival lose` ; read it: `hyprctl gpu-survival`.
#include <any>
#include <array>
#include <chrono>
#include <cstdlib>
#include <format>
#include <functional>
#include <map>
#include <optional>
#include <ranges>
#include <set>
#include <sstream>
#include <string>
#include <unordered_map>
#include <vector>
#include <sys/mman.h>
#include <sys/stat.h>
#include <libudev.h>

// Hyprland's own state is private to it: the official plugins read it this way too.
#define private public
#define protected public
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/state/FadingOutState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/helpers/Format.hpp>
#include <hyprland/src/ipc/s1/S1.hpp>
#include <hyprland/src/managers/screenshare/ScreenshareManager.hpp>
#include <hyprland/src/notification/NotificationOverlay.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/output/MonitorResources.hpp>
#include <hyprland/src/plugins/HookSystem.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/pointer/PointerManager.hpp>
#include <hyprland/src/protocols/LinuxDMABUF.hpp>
#include <hyprland/src/protocols/MesaDRM.hpp>
#include <hyprland/src/protocols/SinglePixel.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/protocols/core/Shm.hpp>
#include <hyprland/src/protocols/types/DMABuffer.hpp>
#include <hyprland/src/render/GLRenderer.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/decorations/CHyprGroupBarDecoration.hpp>
#include <hyprland/src/render/gl/GLTexture.hpp>
#include <hyprland/src/render/gl/blur/Provider.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#undef private
#undef protected
#include <syslog.h> // after Hyprland's: its LOG_* macros break their names

using namespace Render;
using namespace Render::GL;
using Clock = std::chrono::steady_clock;

namespace {
    // The last memory a client drew a surface in: only the mapping is held (one per surface, dropped with it).
    struct SMemory {
        SP<CSHMPool> pool;
        int32_t      offset = 0, stride = 0;
        uint32_t     format = 0;
        Vector2D     size;
    };
    struct SWatched {
        SMemory             memory;
        CHyprSignalListener commit, destroy;
    };

    HANDLE                                            g_handle = nullptr;
    std::unordered_map<CWLSurfaceResource*, SWatched> g_surfaces;
    std::vector<CWLSurfaceResource*>                  g_gone;
    CHyprSignalListener                               g_newSurface;
    CFunctionHook *                                   g_beginRender = nullptr, *g_begin = nullptr;
    SP<IPC::Socket1::SCommand>                        g_command;
    wl_event_source *                                 g_retry = nullptr, *g_kernel = nullptr;
    udev*                                             g_udev    = nullptr;
    udev_monitor*                                     g_monitor = nullptr;

    bool                                              g_lost      = false;
    bool                                              g_simulated = false;
    Clock::time_point                                 g_lostAt;
    long                                              g_waitS = 10;
    int                                               g_count = 0, g_refilled = 0;
    long                                              g_lastMs = 0;

    constexpr int                                     RETRY_MS = 100;
    constexpr GLsizei                                 NAMES    = 4096; // at least; more when a live image has a higher number

    // The system's journal: Hyprland's own log is off by default and dies with its session.
    void say(const std::string& text) {
        syslog(LOG_WARNING, "gpu-survival: %s", text.c_str());
    }

    // --- what the windows are drawn from

    void remember(CWLSurfaceResource* surface, WP<SSurfaceState> state) {
        if (!state || !state->updated.bits.buffer)
            return;
        auto& memory = g_surfaces[surface].memory;
        memory       = {};
        if (!state->buffer || state->buffer->type() != Aquamarine::eBufferType::BUFFER_TYPE_SHM)
            return;
        if (const auto* shm = dynamic_cast<CWLSHMBuffer*>(state->buffer.m_buffer.get()); shm && shm->m_pool)
            memory = {.pool = shm->m_pool, .offset = shm->m_offset, .stride = shm->m_stride, .format = shm->m_fmt, .size = shm->size};
    }

    void watch(SP<CWLSurfaceResource> surface) {
        for (const auto* gone : g_gone)
            g_surfaces.erase(const_cast<CWLSurfaceResource*>(gone));
        g_gone.clear();
        auto* const raw     = surface.get();
        auto&       watched = g_surfaces[raw];
        watched.commit      = surface->m_events.stateCommit.listen([raw](WP<SSurfaceState> state) { remember(raw, state); });
        watched.destroy     = surface->m_events.destroy.listen([raw] {
            g_gone.emplace_back(raw); // erased later: a listener cannot erase itself while it runs
            if (const auto it = g_surfaces.find(raw); it != g_surfaces.end())
                it->second.memory = {};
        });
    }

    // Still whole? A client may have cut its file since: reading past its end would kill the desktop.
    bool readable(const SMemory& m) {
        if (!m.pool || m.pool->m_data == MAP_FAILED || m.offset < 0 || m.stride <= 0 || m.size.y < 1)
            return false;
        const size_t end = sc<size_t>(m.offset) + sc<size_t>(m.stride) * sc<size_t>(m.size.y);
        struct stat  st;
        return end <= m.pool->m_size && fstat(m.pool->m_fd.get(), &st) == 0 && sc<size_t>(st.st_size) >= end;
    }

    SP<ITexture> again(const SP<ITexture>& old, uint32_t drmFormat, uint8_t* data, uint32_t stride, const Vector2D& size) {
        auto fresh = g_pHyprRenderer->createTexture(drmFormat, data, stride, size, old && old->m_keepDataCopy, old && old->m_opaque);
        if (fresh && old)
            fresh->m_transform = old->m_transform;
        return fresh;
    }

    // An image shared with another program: the memory is the kernel's, only the binding died with the context.
    void bindAgain(const SP<ITexture>& texture) {
        auto* const gl = dynamic_cast<CGLTexture*>(texture.get());
        if (!gl || !gl->m_eglImage)
            return;
        gl->m_cachedStates.fill(std::nullopt);
        gl->bind();
        gl->setTexParameter(GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        gl->setTexParameter(GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        g_pHyprOpenGL->m_proc.glEGLImageTargetTexture2DOES(gl->m_target, gl->m_eglImage);
        gl->unbind();
        g_refilled++;
    }

    std::vector<SP<ITexture>> sharedImages() {
        std::vector<SP<ITexture>> all;
        std::set<ITexture*>       seen;
        const auto                add = [&](const SP<ITexture>& t) {
            if (t && t->isDMA() && seen.insert(t.get()).second)
                all.emplace_back(t);
        };
        if (PROTO::linuxDma)
            for (const auto& b : PROTO::linuxDma->m_buffers)
                if (b && b->m_buffer)
                    add(b->m_buffer->m_texture);
        if (PROTO::mesaDRM)
            for (const auto& b : PROTO::mesaDRM->m_buffers)
                if (b && b->m_buffer)
                    add(b->m_buffer->m_texture);
        PROTO::compositor->forEachSurface([&](SP<CWLSurfaceResource> s) {
            add(s->m_current.texture);
            add(s->m_pending.texture);
        });
        return all;
    }

    void refillWindows() {
        for (const auto& t : sharedImages())
            bindAgain(t);
        if (PROTO::singlePixel)
            for (const auto& b : PROTO::singlePixel->m_buffers)
                if (b && b->m_buffer) {
                    auto [data, format, stride] = b->m_buffer->beginDataPtr(0);
                    b->m_buffer->m_texture      = again(b->m_buffer->m_texture, format, data, stride, {1, 1});
                }
        PROTO::compositor->forEachSurface([&](SP<CWLSurfaceResource> s) {
            auto& texture = s->m_current.texture;
            if (!texture || texture->isDMA())
                return;
            const auto it = g_surfaces.find(s.get());
            if (it == g_surfaces.end() || !readable(it->second.memory)) {
                say(std::format("surface {:x}: nothing to fill it from, black until it draws again", rc<uintptr_t>(s.get())));
                return;
            }
            const auto& m = it->second.memory;
            texture       = again(texture, NFormatUtils::shmToDRM(m.format), sc<uint8_t*>(m.pool->m_data) + m.offset, m.stride, m.size);
            g_refilled++;
        });
    }

    // --- the context

    GLuint highestName() {
        GLuint highest = NAMES;
        for (const auto& t : sharedImages())
            highest = std::max(highest, dynamic_cast<CGLTexture*>(t.get())->m_texID * 2);
        return highest;
    }

    void reserveNames(GLsizei n) {
        std::vector<GLuint> names(n);
        glGenTextures(n, names.data());
        glGenFramebuffers(n, names.data());
        glGenRenderbuffers(n, names.data());
    }

    // The card answers again? Asked with a context of our own: Hyprland's initEGL() ends the program when it cannot make one.
    bool cardAnswers() {
        auto&        gl = *g_pHyprOpenGL;
        const EGLint attributes[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_OPENGL_RESET_NOTIFICATION_STRATEGY_EXT, EGL_LOSE_CONTEXT_ON_RESET_EXT, EGL_NONE};
        const auto   probe        = eglCreateContext(gl.m_eglDisplay, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, attributes);
        if (probe == EGL_NO_CONTEXT)
            return false;
        bool ok = eglMakeCurrent(gl.m_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, probe);
        if (ok) {
            GLuint texture = 0, fb = 0;
            glGenTextures(1, &texture);
            glBindTexture(GL_TEXTURE_2D, texture);
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
            glGenFramebuffers(1, &fb);
            glBindFramebuffer(GL_FRAMEBUFFER, fb);
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
            glClearColor(1.F, 1.F, 1.F, 1.F);
            glClear(GL_COLOR_BUFFER_BIT);
            std::array<uint8_t, 4> pixel = {};
            glReadPixels(0, 0, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel.data());
            ok = pixel[0] == 255 && glGetGraphicsResetStatus() == GL_NO_ERROR;
        }
        eglMakeCurrent(gl.m_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroyContext(gl.m_eglDisplay, probe);
        return ok;
    }

    void newContext() {
        auto&      gl    = *g_pHyprOpenGL;
        const auto old   = gl.m_eglContext;
        const auto names = highestName();
        eglMakeCurrent(gl.m_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        gl.initEGL(gl.m_gbmDevice != nullptr); // same display, Hyprland's own attributes
        eglDestroyContext(gl.m_eglDisplay, old);
        reserveNames(names);
        // Hyprland's shadow of the GL state goes back to GL's defaults, as at the birth of a context.
        gl.m_lastViewport     = {};
        gl.m_capStatus        = {};
        gl.m_activeTexture    = GL_TEXTURE0;
        gl.m_boundArrayBuffer = 0;
        gl.m_boundDrawFB = gl.m_boundReadFB = 0;
        gl.m_blendSFactor                   = GL_ONE;
        gl.m_blendDFactor                   = GL_ZERO;
        gl.m_blend                          = false;
        gl.m_currentProgram                 = 0;
    }

    // --- what Hyprland makes again by itself once it is dropped

    void dropRenderer() {
        auto& gl       = *g_pHyprOpenGL;
        auto& renderer = *dc<CHyprGLRenderer*>(g_pHyprRenderer.get());
        gl.m_monitorBGFBs.clear();
        gl.initShaders();
        gl.m_finalScreenShader        = makeShared<CShader>();
        renderer.m_reloadScreenShader = true;
        renderer.m_renderbuffers.clear();
        renderer.m_context.m_usedAsyncBuffers.clear();
        renderer.m_pendingBufferUses.clear();
        renderer.m_blur.reset();
        renderer.refreshBlurProvider();
        renderer.initAssets();
        if (renderer.m_lockDeadTexture) {
            renderer.ensureLockTexturesRendered(false);
            renderer.ensureLockTexturesRendered(true);
        }
    }

    void dropDesktop() {
        Desktop::fadingOutState()->clear();
        for (const auto& s : Screenshare::mgr()->m_sessions)
            if (s)
                s->m_tempFB.reset();
        for (const auto& n : Notification::overlay()->m_notifications)
            n->m_cache = {};
        refreshGroupBarGradients();
        for (const auto& w : Desktop::windowState()->windows())
            for (const auto& d : w->presentation().decorations())
                if (auto* bar = dynamic_cast<CHyprGroupBarDecoration*>(d.get()))
                    bar->m_titleTexs.titleTexs.clear();
        auto& pointer = *Pointer::mgr();
        for (auto& i : pointer.m_cursorImages)
            i.bufferTex.reset();
        pointer.m_currentCursorImage.bufferTex.reset();
    }

    void dropMonitors() {
        for (const auto& m : State::monitorState()->monitors()) {
            m->m_resources.reset();
            m->m_background.reset();
            m->m_splash.reset();
            m->m_blurFBDirty = true;
            m->m_inFence.reset();
            m->m_output->state->resetExplicitFences();
            if (const auto& icc = m->m_imageDescription->value().icc; icc.lutTexture)
                const_cast<SP<ITexture>&>(icc.lutTexture) = g_pHyprRenderer->createTexture(icc.lutDataPacked, icc.lutSize);
        }
    }

    void drawEverything() {
        for (const auto& m : State::monitorState()->monitors()) {
            m->m_damage.damageEntire();
            m->m_forceFullFrames = 5; // every buffer of the swapchain lost its image
            m->scheduleFrame();
        }
    }

    // --- the recovery

    bool lost() {
        if (g_lost)
            return true;
        g_pHyprOpenGL->makeEGLCurrent();
        const auto status = glGetGraphicsResetStatus();
        if (status == GL_NO_ERROR)
            return false;
        g_lost   = true;
        g_lostAt = Clock::now();
        say(std::format("the graphics card was restarted (status {:x}), making the desktop's images again", status));
        return true;
    }

    // true = the desktop can draw. 🛑 Outside a render only.
    bool recover() {
        if (!lost())
            return true;
        if (!cardAnswers()) {
            if (Clock::now() - g_lostAt > std::chrono::seconds(g_waitS)) {
                say(std::format("the card did not come back in {} s: Hyprland ends, its launcher brings it back", g_waitS));
                std::abort();
            }
            wl_event_source_timer_update(g_retry, RETRY_MS);
            return false;
        }
        g_refilled = 0;
        newContext();
        dropRenderer();
        dropDesktop();
        dropMonitors();
        refillWindows();
        g_lost = g_simulated = false;
        g_count++;
        g_lastMs = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - g_lostAt).count();
        say(std::format("desktop back in {} ms, {} images filled again", g_lastMs, g_refilled));
        drawEverything();
        Pointer::mgr()->updateCursorBackend();
        return true;
    }

    int onRetry(void*) {
        if (g_lost && !g_pHyprRenderer->m_context.active())
            recover();
        return 0;
    }

    // The kernel says « device wedged » when a card was restarted: an idle desktop draws nothing and would stay black.
    int onKernel(int, uint32_t, void*) {
        auto* const device = udev_monitor_receive_device(g_monitor);
        if (!device)
            return 0;
        const bool wedged = udev_device_get_property_value(device, "WEDGED");
        udev_device_unref(device);
        if (wedged && !g_pHyprRenderer->m_context.active())
            recover();
        return 0;
    }

    // --- the two doors of every drawing

    bool onBeginRender(IHyprRenderer* self, PHLMONITOR monitor, CRegion& damage, eRenderMode mode, SP<IHLBuffer> buffer, SP<IFramebuffer> fb, bool simple,
                       const SRenderOptions& options, std::optional<Monitor::CDamageRing::CTransaction>* transaction) {
        // A framebuffer or a buffer made before the loss belongs to the caller: that one drawing is given up, the next is whole.
        const bool WAS_LOST = !self->m_context.active() && lost();
        if (WAS_LOST && (!recover() || fb))
            return false;
        return rc<decltype(&onBeginRender)>(g_beginRender->m_original)(self, monitor, damage, mode, buffer, fb, simple, options, transaction);
    }

    bool onBegin(CHyprOpenGLImpl* self, CRenderContext& ctx, PHLMONITOR monitor, const CRegion& damage, SP<IFramebuffer> fb, std::optional<CRegion> finalDamage) {
        if (lost()) { // between the two doors: this frame is given up, the timer recovers outside the render
            wl_event_source_timer_update(g_retry, 1);
            return false;
        }
        return rc<decltype(&onBegin)>(g_begin->m_original)(self, ctx, monitor, damage, fb, finalDamage);
    }

    IPC::Socket1::SResponse onCommand(const IPC::Socket1::SRequest& request) {
        if (request.command.contains("lose")) {
            g_lost = g_simulated = true;
            g_lostAt             = Clock::now();
            wl_event_source_timer_update(g_retry, 1);
            return "ok";
        }
        return std::format("recoveries {} last {} ms images {}", g_count, g_lastMs, g_refilled);
    }

    CFunctionHook* door(void* source, void* destination) {
        auto* const hook = HyprlandAPI::createFunctionHook(g_handle, source, destination);
        if (!hook || !hook->hook())
            throw std::runtime_error("[gpu-survival] a door of the drawing cannot be watched");
        return hook;
    }
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    g_handle = handle;
    if (std::string{__hyprland_api_get_hash()} != __hyprland_api_get_client_hash())
        throw std::runtime_error("[gpu-survival] built for another Hyprland");
    if (g_pHyprRenderer->type() != IHyprRenderer::RT_GL)
        throw std::runtime_error("[gpu-survival] the renderer is not OpenGL");
    if (const char* s = getenv("REPRISE_CARTE_ATTENTE_S"); s && atol(s) > 0)
        g_waitS = atol(s);

    PROTO::compositor->forEachSurface([](SP<CWLSurfaceResource> s) { watch(s); });
    g_newSurface = PROTO::compositor->m_events.newSurface.listen([](SP<CWLSurfaceResource> s) { watch(s); });

    g_retry = wl_event_loop_add_timer(g_pCompositor->m_wlEventLoop, onRetry, nullptr);
    if ((g_udev = udev_new()) && (g_monitor = udev_monitor_new_from_netlink(g_udev, "kernel"))) {
        udev_monitor_filter_add_match_subsystem_devtype(g_monitor, "drm", nullptr);
        udev_monitor_enable_receiving(g_monitor);
        g_kernel = wl_event_loop_add_fd(g_pCompositor->m_wlEventLoop, udev_monitor_get_fd(g_monitor), WL_EVENT_READABLE, onKernel, nullptr);
    }

    g_command     = HyprlandAPI::registerHyprCtlCommand(handle, {.name = "gpu-survival", .match = IPC::Socket1::COMMAND_MATCH_PREFIX, .handler = onCommand});
    g_beginRender = door((void*)&IHyprRenderer::beginRender, (void*)&onBeginRender);
    g_begin       = door((void*)&CHyprOpenGLImpl::begin, (void*)&onBegin);
    say("ready");
    return {"gpu-survival", "The desktop survives a restart of the graphics card", "coquille", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    if (g_retry)
        wl_event_source_remove(g_retry);
    if (g_kernel)
        wl_event_source_remove(g_kernel);
    if (g_monitor)
        udev_monitor_unref(g_monitor);
    if (g_udev)
        udev_unref(g_udev);
    g_newSurface.reset();
    g_surfaces.clear();
}
