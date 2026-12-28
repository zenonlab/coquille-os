// THE KEYBOARD OF THE WINDOW (28/12/2026): the window in front is enough for EVERY key to go to the OS, the Windows key
// included, wherever the mouse is. QEMU alone holds the keyboard only while the mouse is on its picture (gtk's grab-on-hover,
// measured with a neutral key): the mouse on the title bar, and Windows+1 opened a program of the real Windows under the
// operator's eyes. Its other grab (Ctrl+Alt+G) holds the mouse too. So the keys are taken here, before Windows reads them, and
// handed to QEMU by its own control pipe, by PLACE on the keyboard (its key numbers are the keyboard's own scan codes).
// 🛑 Nothing slow in OnKey: Windows waits for it at every key of the whole PC, and drops for good a listener that is late.
//    It only queues; another thread writes. Taken again each time the window comes in front: a dropped one heals by itself.
// 🛑 A key whose press was not taken here is never released here: its release belongs to whoever saw the press.
// To leave with the keyboard held: a click outside the window (Alt+Tab belongs to the OS, as in every virtual PC).
// Ctrl+Alt+Del never comes here, Windows keeps it: the keys held at that moment are released (desktop switch).
// QEMU's own grab stays as the net if this thread dies. Compiled by Windows' own compiler (C# 5), nothing to install.
using System; using System.Collections.Concurrent; using System.Collections.Generic; using System.IO; using System.IO.Pipes;
using System.Runtime.InteropServices; using System.Text; using System.Threading;
namespace Coquille {
public static class Keyboard {
  delegate IntPtr KeyProc(int code, IntPtr w, IntPtr l);
  delegate void EventProc(IntPtr hook, uint e, IntPtr h, int obj, int child, uint thread, uint time);
  [StructLayout(LayoutKind.Sequential)] struct Key { public uint Vk, Scan, Flags, Time; public IntPtr Extra; }
  [StructLayout(LayoutKind.Sequential)] struct Msg { public IntPtr H; public uint M; public IntPtr W, L; public uint T; public int X, Y; }
  [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int id, KeyProc p, IntPtr module, uint thread);
  [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int code, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint from, uint to, IntPtr module, EventProc p, uint pid, uint thread, uint flags);
  [DllImport("user32.dll")] static extern int GetMessage(out Msg m, IntPtr h, uint a, uint b);
  [DllImport("user32.dll")] static extern bool PostThreadMessage(uint thread, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string name);
  [DllImport("kernel32.dll")] static extern bool GetNamedPipeServerProcessId(IntPtr pipe, out uint pid);

  static readonly BlockingCollection<int> queue = new BlockingCollection<int>();
  static readonly HashSet<int> held = new HashSet<int>();
  static readonly KeyProc onKey = OnKey; static readonly EventProc onEvent = OnEvent;   // kept: Windows calls them all along
  static IntPtr hook, window; static uint owner;

  // The keyboard's place number as QEMU counts it: the scan code, 0x80 more for the second set. Three keys Windows marks otherwise.
  public static int Place(uint vk, uint scan, bool second) {
    if (vk == 0x90) return 0x45;   // Num Lock, marked second set by Windows alone
    if (vk == 0x13) return 0xC6;   // Pause, which borrows Num Lock's code
    if (vk == 0xA1) return 0x36;   // right Shift, marked second set by Windows alone
    if (scan == 0 || scan > 0x7F) return 0;   // no place: typed by a program, or the Ctrl that Windows invents before AltGr
    return (int)scan | (second ? 0x80 : 0);
  }
  static bool InFront() {
    var h = GetForegroundWindow(); uint pid; GetWindowThreadProcessId(h, out pid);
    if (h == IntPtr.Zero || pid != owner) return false;
    window = h; return true;
  }
  static IntPtr OnKey(int code, IntPtr w, IntPtr l) {
    if (code == 0) {
      var k = (Key)Marshal.PtrToStructure(l, typeof(Key)); bool up = (k.Flags & 0x80) != 0; int place = Place(k.Vk, k.Scan, (k.Flags & 1) != 0);
      if (up) { if (held.Remove(place)) { queue.Add(-place); return (IntPtr)1; } }
      else if (InFront()) {
        if (k.Vk == 0xA2 && k.Scan > 0x7F) return (IntPtr)1;   // AltGr's invented Ctrl
        if (place != 0) { held.Add(place); queue.Add(place); return (IntPtr)1; }
      }
    }
    return CallNextHookEx(IntPtr.Zero, code, w, l);
  }
  static void Listen() {
    if (hook != IntPtr.Zero) UnhookWindowsHookEx(hook);
    hook = SetWindowsHookEx(13, onKey, GetModuleHandle(null), 0);
  }
  static void OnEvent(IntPtr h, uint e, IntPtr w, int obj, int child, uint thread, uint time) {
    // Another window in front, or Windows' own screen (0x20): nothing stays pressed in the OS.
    if (e == 0x20 || !InFront()) { foreach (int p in held) queue.Add(-p); held.Clear(); } else Listen();
  }
  static void Write(StreamWriter to) {
    var s = new StringBuilder();
    foreach (int k in queue.GetConsumingEnumerable()) {
      s.Clear(); s.Append("{\"execute\":\"input-send-event\",\"arguments\":{\"events\":[{\"type\":\"key\",\"data\":{\"down\":").Append(k > 0 ? "true" : "false")
        .Append(",\"key\":{\"type\":\"number\",\"data\":").Append(Math.Abs(k)).Append("}}}]}}");
      try { to.WriteLine(s.ToString()); } catch (IOException) { return; }
      PostMessage(window, 0, IntPtr.Zero, IntPtr.Zero);   // QEMU looks at its pipe only when something wakes it
    }
  }
  // 🛑 A thread of its own, never a PowerShell one: PowerShell waits for its own before it ends, and an opening refused at the
  // memory door then stayed for good, the next click told « already open » (measured 28/12/2026).
  public static void Start(string name) { var t = new Thread(() => Serve(name)); t.IsBackground = true; t.Start(); }
  // Until QEMU is gone. It does not start before its pipe is opened: that comes first.
  static void Serve(string name) {
    var pipe = new NamedPipeClientStream(".", name, PipeDirection.InOut, PipeOptions.Asynchronous);
    // Not there while the memory door is waited for: asked for without holding a processor.
    while (!pipe.IsConnected) { try { pipe.Connect(0); } catch (TimeoutException) { Thread.Sleep(100); } catch (IOException) { Thread.Sleep(100); } }
    GetNamedPipeServerProcessId(pipe.SafePipeHandle.DangerousGetHandle(), out owner);
    uint me = GetCurrentThreadId();
    var to = new StreamWriter(pipe, new UTF8Encoding(false)); to.AutoFlush = true; to.WriteLine("{\"execute\":\"qmp_capabilities\"}");
    var reads = new Thread(() => { var b = new byte[4096]; try { while (pipe.Read(b, 0, b.Length) > 0) { } } catch (IOException) { } PostThreadMessage(me, 0x12, IntPtr.Zero, IntPtr.Zero); });
    var writes = new Thread(() => Write(to));
    reads.IsBackground = writes.IsBackground = true; reads.Start(); writes.Start();
    SetWinEventHook(3, 3, IntPtr.Zero, onEvent, 0, 0, 0); SetWinEventHook(0x20, 0x20, IntPtr.Zero, onEvent, 0, 0, 0);
    Listen();
    Msg m; while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { }
    UnhookWindowsHookEx(hook); queue.CompleteAdding();
  }
}
}
