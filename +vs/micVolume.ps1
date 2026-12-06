# micVolume.ps1 - read / set the input (capture) volume of Windows audio endpoints (Core Audio)
# Called by vs.micVolume. Windows PowerShell 5.1. ASCII only (PS 5.1 reads BOM-less files in the system code page).
# -Db would clash with the -Debug alias (common parameters of an advanced script), so it is -Decibel.
#   -Out <file>               : write one line per active capture endpoint (UTF-8):
#                               id <TAB> default(0/1) <TAB> scalar <TAB> dB <TAB> mindB <TAB> maxdB <TAB> friendly name
#   -Id <endpoint id> -Decibel <x> : set the master volume level (dB, clipped to the range) before listing
#   -Id <endpoint id> -Scalar <0..1> : set the volume as Windows Settings shows it (percent / 100)
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Id = "",
    [double]$Decibel = [double]::NaN,
    [double]$Scalar = [double]::NaN
)
$ErrorActionPreference = "Stop"
$code = @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace S2v {
  [StructLayout(LayoutKind.Sequential)] public struct PropKey { public Guid fmtid; public int pid; }
  [StructLayout(LayoutKind.Explicit)] public struct PropVar {
    [FieldOffset(0)] public short vt; [FieldOffset(8)] public IntPtr p; [FieldOffset(16)] public IntPtr pad; }
  [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IPropertyStore {
    int GetCount(out int c); int GetAt(int i, out PropKey k); int GetValue(ref PropKey k, out PropVar v);
    int SetValue(ref PropKey k, ref PropVar v); int Commit(); }
  [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IMMDevice {
    int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    int OpenPropertyStore(int access, out IPropertyStore ps);
    int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id); int GetState(out int s); }
  [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IMMDeviceCollection { int GetCount(out int n); int Item(int i, out IMMDevice d); }
  [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IMMDeviceEnumerator {
    int EnumAudioEndpoints(int flow, int mask, out IMMDeviceCollection c);
    int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice d); }
  [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IAudioEndpointVolume {
    int RegisterControlChangeNotify(IntPtr p); int UnregisterControlChangeNotify(IntPtr p);
    int GetChannelCount(out int n);
    int SetMasterVolumeLevel(float db, ref Guid ctx); int SetMasterVolumeLevelScalar(float s, ref Guid ctx);
    int GetMasterVolumeLevel(out float db); int GetMasterVolumeLevelScalar(out float s);
    int SetChannelVolumeLevel(int ch, float db, ref Guid ctx); int SetChannelVolumeLevelScalar(int ch, float s, ref Guid ctx);
    int GetChannelVolumeLevel(int ch, out float db); int GetChannelVolumeLevelScalar(int ch, out float s);
    int SetMute(bool m, ref Guid ctx); int GetMute(out bool m);
    int GetVolumeStepInfo(out int step, out int count); int VolumeStepUp(ref Guid ctx); int VolumeStepDown(ref Guid ctx);
    int QueryHardwareSupport(out int mask); int GetVolumeRange(out float min, out float max, out float inc); }
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] public class MMDeviceEnumeratorCom { }
  public static class Mic {
    static IAudioEndpointVolume Vol(IMMDevice d) {
      Guid iid = typeof(IAudioEndpointVolume).GUID; object o;
      Marshal.ThrowExceptionForHR(d.Activate(ref iid, 23, IntPtr.Zero, out o));
      return (IAudioEndpointVolume)o; }
    static string Name(IMMDevice d) {
      IPropertyStore ps; Marshal.ThrowExceptionForHR(d.OpenPropertyStore(0, out ps));
      PropKey k = new PropKey(); k.fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"); k.pid = 14;
      PropVar v; Marshal.ThrowExceptionForHR(ps.GetValue(ref k, out v));
      return v.vt == 31 ? Marshal.PtrToStringUni(v.p) : ""; }
    public static List<string> Run(string setId, double db, double sc) {
      var e = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
      string defId = "";
      IMMDevice def;
      if (e.GetDefaultAudioEndpoint(1, 0, out def) == 0) def.GetId(out defId);
      IMMDeviceCollection c; Marshal.ThrowExceptionForHR(e.EnumAudioEndpoints(1, 1, out c));
      int n; c.GetCount(out n);
      var lines = new List<string>();
      Guid ctx = Guid.Empty;
      for (int i = 0; i < n; i++) {
        IMMDevice d; c.Item(i, out d);
        string id; d.GetId(out id);
        var v = Vol(d);
        float min, max, inc; v.GetVolumeRange(out min, out max, out inc);
        if (id == setId && !double.IsNaN(db)) {
          float x = (float)Math.Max(min, Math.Min(max, db));
          Marshal.ThrowExceptionForHR(v.SetMasterVolumeLevel(x, ref ctx)); }
        if (id == setId && !double.IsNaN(sc)) {
          Marshal.ThrowExceptionForHR(v.SetMasterVolumeLevelScalar((float)Math.Max(0, Math.Min(1, sc)), ref ctx)); }
        float s, l; v.GetMasterVolumeLevelScalar(out s); v.GetMasterVolumeLevel(out l);
        var inv = System.Globalization.CultureInfo.InvariantCulture;
        lines.Add(id + "\t" + (id == defId ? "1" : "0") + "\t" + s.ToString("R", inv) + "\t" + l.ToString("R", inv) +
          "\t" + min.ToString("R", inv) + "\t" + max.ToString("R", inv) + "\t" + Name(d)); }
      return lines; }
  }
}
"@
Add-Type -TypeDefinition $code -Language CSharp
$lines = [S2v.Mic]::Run($Id, $Decibel, $Scalar)
[System.IO.File]::WriteAllLines($Out, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
