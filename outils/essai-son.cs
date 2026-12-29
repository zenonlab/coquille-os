// WHAT WINDOWS HEARS OF ONE PROGRAM (28/12/2026): the loudest level its sound reaches, read at Windows' own meter for that program
// alone, before the loudspeaker's volume: nothing recorded, nothing else of the PC listened to. Used by essai-vraie-fenetre.ps1.
using System; using System.Runtime.InteropServices;
public static class Son {
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class Devices { }
  [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IDevices { int EnumAudioEndpoints(int flow, int state, out IntPtr all); int GetDefaultAudioEndpoint(int flow, int role, out IDevice device); }
  [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IDevice { int Activate(ref Guid id, int context, IntPtr with, [MarshalAs(UnmanagedType.IUnknown)] out object it); }
  [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IManager { int GetAudioSessionControl(IntPtr id, int flags, out IntPtr c); int GetSimpleAudioVolume(IntPtr id, int flags, out IntPtr v); int GetSessionEnumerator(out ISessions all); }
  [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ISessions { int GetCount(out int n); int GetSession(int i, [MarshalAs(UnmanagedType.IUnknown)] out object session); }
  [ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ISession {
    int GetState(out int s); int GetDisplayName(out IntPtr s); int SetDisplayName(IntPtr s, IntPtr c); int GetIconPath(out IntPtr s); int SetIconPath(IntPtr s, IntPtr c);
    int GetGroupingParam(out Guid g); int SetGroupingParam(IntPtr g, IntPtr c); int RegisterNotification(IntPtr n); int UnregisterNotification(IntPtr n);
    int GetSessionIdentifier(out IntPtr s); int GetSessionInstanceIdentifier(out IntPtr s); int GetProcessId(out uint pid);
  }
  [ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMeter { int GetPeakValue(out float level); }
  // In thousandths of the loudest possible; 0: silent, or no sound opened by this program.
  public static int Level(int pid) {
    IDevice device; object it; ISessions all; int n; float best = 0; var id = typeof(IManager).GUID;
    if (((IDevices)new Devices()).GetDefaultAudioEndpoint(0, 1, out device) != 0) return 0;
    if (device.Activate(ref id, 23, IntPtr.Zero, out it) != 0 || ((IManager)it).GetSessionEnumerator(out all) != 0) return 0;
    all.GetCount(out n);
    for (int i = 0; i < n; i++) {
      object s; uint of; float level; all.GetSession(i, out s); ((ISession)s).GetProcessId(out of);
      if (of == pid && ((IMeter)s).GetPeakValue(out level) == 0 && level > best) best = level;
    }
    return (int)(best * 1000);
  }
}
