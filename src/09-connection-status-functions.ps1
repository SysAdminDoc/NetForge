# ============================================================================
# CONNECTION STATUS FUNCTIONS
# ============================================================================
# Native WLAN API and Network List Manager readers. netsh prints translated labels, so its text can't be
# parsed on other display languages, and it guesses the band. The network ID needs the NLM vtable, since
# its GUID results don't pass through IDispatch. Compiling takes a few seconds, so only background workers
# compile it, and the UI thread waits for them.
$script:NativeNetworkSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace NetForge
{
    public class WlanConnectionRecord
    {
        public Guid InterfaceGuid;
        public string Description = "";
        public int State;
        public int ConnectionError;
        public string ProfileName = "";
        public string Ssid = "";
        public string Bssid = "";
        public int PhyType;
        public uint SignalQuality;
        public uint RxRateKbps;
        public uint TxRateKbps;
        public bool SecurityEnabled;
        public int AuthAlgorithm;
        public int CipherAlgorithm;
        public uint ChannelNumber;
        public uint CenterFrequencyKhz;
        public int Rssi;
    }

    public class WlanNetworkRecord
    {
        public string Ssid = "";
        public string ProfileName = "";
        public int BssType;
        public uint NumberOfBssids;
        public bool Connectable;
        public int[] PhyTypes = new int[0];
        public uint SignalQuality;
        public bool SecurityEnabled;
        public int AuthAlgorithm;
        public int CipherAlgorithm;
        public uint Flags;
    }

    public class WlanBssRecord
    {
        public string Ssid = "";
        public string Bssid = "";
        public int BssType;
        public int PhyType;
        public int Rssi;
        public uint LinkQuality;
        public uint CenterFrequencyKhz;
    }

    public class WlanScanRecord
    {
        public Guid InterfaceGuid;
        public string Description = "";
        public int State;
        public int ScanError;
        public int NetworkError;
        public int BssError;
        public WlanNetworkRecord[] Networks = new WlanNetworkRecord[0];
        public WlanBssRecord[] BssEntries = new WlanBssRecord[0];
    }

    public class WlanResult
    {
        public int Error;
        public WlanConnectionRecord[] Interfaces = new WlanConnectionRecord[0];
        public WlanScanRecord[] Scans = new WlanScanRecord[0];
    }

    public static class Wlan
    {
        [DllImport("wlanapi.dll")]
        static extern uint WlanOpenHandle(uint dwClientVersion, IntPtr pReserved, out uint pdwNegotiatedVersion, out IntPtr phClientHandle);
        [DllImport("wlanapi.dll")]
        static extern uint WlanCloseHandle(IntPtr hClientHandle, IntPtr pReserved);
        [DllImport("wlanapi.dll")]
        static extern uint WlanEnumInterfaces(IntPtr hClientHandle, IntPtr pReserved, out IntPtr ppInterfaceList);
        [DllImport("wlanapi.dll")]
        static extern uint WlanQueryInterface(IntPtr hClientHandle, ref Guid pInterfaceGuid, int OpCode, IntPtr pReserved, out uint pdwDataSize, out IntPtr ppData, out int pWlanOpcodeValueType);
        [DllImport("wlanapi.dll")]
        static extern uint WlanGetAvailableNetworkList(IntPtr hClientHandle, ref Guid pInterfaceGuid, uint dwFlags, IntPtr pReserved, out IntPtr ppAvailableNetworkList);
        [DllImport("wlanapi.dll")]
        static extern uint WlanGetNetworkBssList(IntPtr hClientHandle, ref Guid pInterfaceGuid, IntPtr pDot11Ssid, int dot11BssType, bool bSecurityEnabled, IntPtr pReserved, out IntPtr ppWlanBssList);
        [DllImport("wlanapi.dll")]
        static extern uint WlanScan(IntPtr hClientHandle, ref Guid pInterfaceGuid, IntPtr pDot11Ssid, IntPtr pIeData, IntPtr pReserved);
        [DllImport("wlanapi.dll")]
        static extern void WlanFreeMemory(IntPtr pMemory);

        // Offsets follow wlanapi.h: WLAN_INTERFACE_INFO is 532 bytes, WLAN_AVAILABLE_NETWORK 628, WLAN_BSS_ENTRY 360.
        const int NameBytes = 512;
        const int InterfaceInfoSize = 532;
        const int AvailableNetworkSize = 628;
        const int BssEntrySize = 360;
        const int OpcodeCurrentConnection = 7;
        const int OpcodeChannelNumber = 8;
        const int OpcodeRealtimeConnectionQuality = 19;

        class InterfaceInfo
        {
            public Guid Guid;
            public string Description;
            public int State;
        }

        static string ReadSsid(IntPtr p)
        {
            int length = Marshal.ReadInt32(p);
            if (length <= 0) { return ""; }
            if (length > 32) { length = 32; }
            byte[] bytes = new byte[length];
            Marshal.Copy(IntPtr.Add(p, 4), bytes, 0, length);
            return Encoding.UTF8.GetString(bytes);
        }

        static string ReadMac(IntPtr p)
        {
            byte[] bytes = new byte[6];
            Marshal.Copy(p, bytes, 0, 6);
            return BitConverter.ToString(bytes).Replace('-', ':').ToLowerInvariant();
        }

        static List<InterfaceInfo> EnumInterfaces(IntPtr handle, out uint error)
        {
            List<InterfaceInfo> list = new List<InterfaceInfo>();
            IntPtr data;
            error = WlanEnumInterfaces(handle, IntPtr.Zero, out data);
            if (error != 0) { return list; }
            try
            {
                int count = Marshal.ReadInt32(data);
                for (int i = 0; i < count; i++)
                {
                    IntPtr entry = IntPtr.Add(data, 8 + i * InterfaceInfoSize);
                    byte[] guidBytes = new byte[16];
                    Marshal.Copy(entry, guidBytes, 0, 16);
                    InterfaceInfo info = new InterfaceInfo();
                    info.Guid = new Guid(guidBytes);
                    info.Description = Marshal.PtrToStringUni(IntPtr.Add(entry, 16)) ?? "";
                    info.State = Marshal.ReadInt32(entry, 16 + NameBytes);
                    list.Add(info);
                }
            }
            finally
            {
                WlanFreeMemory(data);
            }
            return list;
        }

        static List<WlanBssRecord> ReadBssList(IntPtr handle, Guid interfaceGuid, out uint error)
        {
            List<WlanBssRecord> list = new List<WlanBssRecord>();
            IntPtr data;
            error = WlanGetNetworkBssList(handle, ref interfaceGuid, IntPtr.Zero, 3, false, IntPtr.Zero, out data);
            if (error != 0) { return list; }
            try
            {
                int count = Marshal.ReadInt32(data, 4);
                for (int i = 0; i < count; i++)
                {
                    IntPtr entry = IntPtr.Add(data, 8 + i * BssEntrySize);
                    WlanBssRecord record = new WlanBssRecord();
                    record.Ssid = ReadSsid(entry);
                    record.Bssid = ReadMac(IntPtr.Add(entry, 40));
                    record.BssType = Marshal.ReadInt32(entry, 48);
                    record.PhyType = Marshal.ReadInt32(entry, 52);
                    record.Rssi = Marshal.ReadInt32(entry, 56);
                    record.LinkQuality = (uint)Marshal.ReadInt32(entry, 60);
                    record.CenterFrequencyKhz = (uint)Marshal.ReadInt32(entry, 92);
                    list.Add(record);
                }
            }
            finally
            {
                WlanFreeMemory(data);
            }
            return list;
        }

        static List<WlanNetworkRecord> ReadNetworkList(IntPtr handle, Guid interfaceGuid, out uint error)
        {
            List<WlanNetworkRecord> list = new List<WlanNetworkRecord>();
            IntPtr data;
            error = WlanGetAvailableNetworkList(handle, ref interfaceGuid, 0, IntPtr.Zero, out data);
            if (error != 0) { return list; }
            try
            {
                int count = Marshal.ReadInt32(data);
                for (int i = 0; i < count; i++)
                {
                    IntPtr entry = IntPtr.Add(data, 8 + i * AvailableNetworkSize);
                    WlanNetworkRecord record = new WlanNetworkRecord();
                    record.ProfileName = Marshal.PtrToStringUni(entry) ?? "";
                    record.Ssid = ReadSsid(IntPtr.Add(entry, NameBytes));
                    record.BssType = Marshal.ReadInt32(entry, 548);
                    record.NumberOfBssids = (uint)Marshal.ReadInt32(entry, 552);
                    record.Connectable = Marshal.ReadInt32(entry, 556) != 0;
                    int phyCount = Math.Min(Math.Max(Marshal.ReadInt32(entry, 564), 0), 8);
                    record.PhyTypes = new int[phyCount];
                    for (int k = 0; k < phyCount; k++) { record.PhyTypes[k] = Marshal.ReadInt32(entry, 568 + 4 * k); }
                    record.SignalQuality = (uint)Marshal.ReadInt32(entry, 604);
                    record.SecurityEnabled = Marshal.ReadInt32(entry, 608) != 0;
                    record.AuthAlgorithm = Marshal.ReadInt32(entry, 612);
                    record.CipherAlgorithm = Marshal.ReadInt32(entry, 616);
                    record.Flags = (uint)Marshal.ReadInt32(entry, 620);
                    list.Add(record);
                }
            }
            finally
            {
                WlanFreeMemory(data);
            }
            return list;
        }

        static void ReadConnection(IntPtr handle, WlanConnectionRecord row)
        {
            Guid interfaceGuid = row.InterfaceGuid;
            uint size;
            IntPtr data;
            int valueType;

            uint error = WlanQueryInterface(handle, ref interfaceGuid, OpcodeCurrentConnection, IntPtr.Zero, out size, out data, out valueType);
            row.ConnectionError = (int)error;
            if (error == 0)
            {
                try
                {
                    row.ProfileName = Marshal.PtrToStringUni(IntPtr.Add(data, 8)) ?? "";
                    row.Ssid = ReadSsid(IntPtr.Add(data, 520));
                    row.Bssid = ReadMac(IntPtr.Add(data, 560));
                    row.PhyType = Marshal.ReadInt32(data, 568);
                    row.SignalQuality = (uint)Marshal.ReadInt32(data, 576);
                    row.RxRateKbps = (uint)Marshal.ReadInt32(data, 580);
                    row.TxRateKbps = (uint)Marshal.ReadInt32(data, 584);
                    row.SecurityEnabled = Marshal.ReadInt32(data, 588) != 0;
                    row.AuthAlgorithm = Marshal.ReadInt32(data, 596);
                    row.CipherAlgorithm = Marshal.ReadInt32(data, 600);
                }
                finally
                {
                    WlanFreeMemory(data);
                }
            }

            if (WlanQueryInterface(handle, ref interfaceGuid, OpcodeChannelNumber, IntPtr.Zero, out size, out data, out valueType) == 0)
            {
                try { row.ChannelNumber = (uint)Marshal.ReadInt32(data); } finally { WlanFreeMemory(data); }
            }

            // Windows 11 24H2 and later report the center frequency of each link here, Wi-Fi 7 multi-link included.
            if (WlanQueryInterface(handle, ref interfaceGuid, OpcodeRealtimeConnectionQuality, IntPtr.Zero, out size, out data, out valueType) == 0)
            {
                try
                {
                    if (size >= 40 && Marshal.ReadInt32(data, 20) > 0)
                    {
                        row.CenterFrequencyKhz = (uint)Marshal.ReadInt32(data, 28) * 1000;
                        row.Rssi = Marshal.ReadInt32(data, 36);
                    }
                }
                finally
                {
                    WlanFreeMemory(data);
                }
            }

            if (row.CenterFrequencyKhz == 0 && row.Bssid.Length > 0)
            {
                uint bssError;
                foreach (WlanBssRecord bss in ReadBssList(handle, interfaceGuid, out bssError))
                {
                    if (bss.Bssid == row.Bssid)
                    {
                        row.CenterFrequencyKhz = bss.CenterFrequencyKhz;
                        if (row.Rssi == 0) { row.Rssi = bss.Rssi; }
                        break;
                    }
                }
            }
        }

        public static WlanResult GetConnections()
        {
            WlanResult result = new WlanResult();
            IntPtr handle;
            uint version;
            uint error = WlanOpenHandle(2, IntPtr.Zero, out version, out handle);
            if (error != 0)
            {
                result.Error = (int)error;
                return result;
            }

            List<WlanConnectionRecord> rows = new List<WlanConnectionRecord>();
            try
            {
                uint enumError;
                foreach (InterfaceInfo info in EnumInterfaces(handle, out enumError))
                {
                    WlanConnectionRecord row = new WlanConnectionRecord();
                    row.InterfaceGuid = info.Guid;
                    row.Description = info.Description;
                    row.State = info.State;
                    if (info.State == 1) { ReadConnection(handle, row); }
                    rows.Add(row);
                }
                result.Error = (int)enumError;
            }
            finally
            {
                WlanCloseHandle(handle, IntPtr.Zero);
            }
            result.Interfaces = rows.ToArray();
            return result;
        }

        public static WlanResult Scan(int waitMilliseconds)
        {
            WlanResult result = new WlanResult();
            IntPtr handle;
            uint version;
            uint error = WlanOpenHandle(2, IntPtr.Zero, out version, out handle);
            if (error != 0)
            {
                result.Error = (int)error;
                return result;
            }

            List<WlanScanRecord> scans = new List<WlanScanRecord>();
            try
            {
                uint enumError;
                List<InterfaceInfo> interfaces = EnumInterfaces(handle, out enumError);
                result.Error = (int)enumError;
                bool started = false;
                foreach (InterfaceInfo info in interfaces)
                {
                    WlanScanRecord scan = new WlanScanRecord();
                    scan.InterfaceGuid = info.Guid;
                    scan.Description = info.Description;
                    scan.State = info.State;
                    Guid interfaceGuid = info.Guid;
                    scan.ScanError = (int)WlanScan(handle, ref interfaceGuid, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
                    if (scan.ScanError == 0) { started = true; }
                    scans.Add(scan);
                }

                // Windows finishes a scan within about four seconds.
                if (started && waitMilliseconds > 0) { Thread.Sleep(waitMilliseconds); }

                foreach (WlanScanRecord scan in scans)
                {
                    uint networkError;
                    uint bssError;
                    scan.Networks = ReadNetworkList(handle, scan.InterfaceGuid, out networkError).ToArray();
                    scan.BssEntries = ReadBssList(handle, scan.InterfaceGuid, out bssError).ToArray();
                    scan.NetworkError = (int)networkError;
                    scan.BssError = (int)bssError;
                }
            }
            finally
            {
                WlanCloseHandle(handle, IntPtr.Zero);
            }
            result.Scans = scans.ToArray();
            return result;
        }
    }

    public class NetworkConnectionRecord
    {
        public Guid AdapterId;
        public Guid NetworkId;
        public string Name = "";
    }

    // Vtable order follows netlistmgr.h. Only the slots up to the last one called are declared.
    [ComImport, Guid("DCB00000-570F-4A9B-8D69-199FDBA5723B"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    interface INlmNetworkListManager
    {
        [return: MarshalAs(UnmanagedType.Interface)] object GetNetworks(int flags);
        [return: MarshalAs(UnmanagedType.Interface)] object GetNetwork(Guid networkId);
        INlmEnumNetworkConnections GetNetworkConnections();
    }

    [ComImport, Guid("DCB00006-570F-4A9B-8D69-199FDBA5723B"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    interface INlmEnumNetworkConnections
    {
        [return: MarshalAs(UnmanagedType.Interface)] object GetNewEnum();
        [PreserveSig] int Next(uint count, [MarshalAs(UnmanagedType.Interface)] out INlmNetworkConnection connection, out uint fetched);
    }

    [ComImport, Guid("DCB00005-570F-4A9B-8D69-199FDBA5723B"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    interface INlmNetworkConnection
    {
        INlmNetwork GetNetwork();
        [return: MarshalAs(UnmanagedType.VariantBool)] bool GetIsConnectedToInternet();
        [return: MarshalAs(UnmanagedType.VariantBool)] bool GetIsConnected();
        int GetConnectivity();
        Guid GetConnectionId();
        Guid GetAdapterId();
    }

    [ComImport, Guid("DCB00002-570F-4A9B-8D69-199FDBA5723B"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    interface INlmNetwork
    {
        [return: MarshalAs(UnmanagedType.BStr)] string GetName();
        void SetName([MarshalAs(UnmanagedType.BStr)] string name);
        [return: MarshalAs(UnmanagedType.BStr)] string GetDescription();
        void SetDescription([MarshalAs(UnmanagedType.BStr)] string description);
        Guid GetNetworkId();
    }

    public static class NetworkList
    {
        public static NetworkConnectionRecord[] GetConnections()
        {
            List<NetworkConnectionRecord> rows = new List<NetworkConnectionRecord>();
            Type managerType = Type.GetTypeFromCLSID(new Guid("DCB00C01-570F-4A9B-8D69-199FDBA5723B"));
            INlmNetworkListManager manager = (INlmNetworkListManager)Activator.CreateInstance(managerType);
            try
            {
                INlmEnumNetworkConnections connections = manager.GetNetworkConnections();
                try
                {
                    while (true)
                    {
                        INlmNetworkConnection connection;
                        uint fetched;
                        if (connections.Next(1, out connection, out fetched) != 0 || fetched == 0 || connection == null) { break; }
                        try
                        {
                            NetworkConnectionRecord row = new NetworkConnectionRecord();
                            row.AdapterId = connection.GetAdapterId();
                            INlmNetwork network = connection.GetNetwork();
                            try
                            {
                                row.NetworkId = network.GetNetworkId();
                                row.Name = network.GetName() ?? "";
                            }
                            finally
                            {
                                Marshal.ReleaseComObject(network);
                            }
                            rows.Add(row);
                        }
                        finally
                        {
                            Marshal.ReleaseComObject(connection);
                        }
                    }
                }
                finally
                {
                    Marshal.ReleaseComObject(connections);
                }
            }
            finally
            {
                Marshal.ReleaseComObject(manager);
            }
            return rows.ToArray();
        }
    }
}
'@

function Test-NativeNetworkType {
    return [bool]("NetForge.NetworkList" -as [type])
}

# Runs inside background workers, which don't have the script's functions. The mutex keeps two workers
# that start together from compiling the same types twice.
$script:NativeNetworkTypeLoader = @'
if (-not ("NetForge.NetworkList" -as [type])) {
    $nativeMutex = New-Object System.Threading.Mutex($false, "Local\NetForge.NativeNetworkType")
    [void]$nativeMutex.WaitOne()
    try {
        if (-not ("NetForge.NetworkList" -as [type])) { Add-Type -TypeDefinition $NativeSource -Language CSharp -ErrorAction Stop }
    } finally {
        $nativeMutex.ReleaseMutex()
        $nativeMutex.Dispose()
    }
}
'@

function Get-WlanFrequencyInfo {
    param([double]$FrequencyKhz)

    $mhz = [int][math]::Round($FrequencyKhz / 1000)
    $band = "--"
    $channel = 0
    if ($mhz -ge 2401 -and $mhz -le 2495) {
        $band = "2.4 GHz"
        $channel = if ($mhz -eq 2484) { 14 } else { [int](($mhz - 2407) / 5) }
    } elseif ($mhz -ge 4900 -and $mhz -lt 5925) {
        $band = "5 GHz"
        $channel = if ($mhz -lt 5000) { [int](($mhz - 4000) / 5) } else { [int](($mhz - 5000) / 5) }
    } elseif ($mhz -ge 5925 -and $mhz -le 7125) {
        $band = "6 GHz"
        $channel = if ($mhz -eq 5935) { 2 } else { [int](($mhz - 5950) / 5) }
    } elseif ($mhz -ge 57000 -and $mhz -le 71000) {
        $band = "60 GHz"
        $channel = [int](($mhz - 56160) / 2160)
    }

    return [pscustomobject]@{ Band = $band; Channel = $channel }
}

function Get-WlanPhyTypeName {
    param([long]$PhyType)

    # DOT11_PHY_TYPE in windot11.h.
    $names = @{ 1 = "FHSS"; 2 = "DSSS"; 3 = "IR"; 4 = "802.11a"; 5 = "802.11b"; 6 = "802.11g"; 7 = "802.11n"; 8 = "802.11ac"; 9 = "802.11ad"; 10 = "802.11ax"; 11 = "802.11be"; 12 = "802.11bn" }
    if ($PhyType -ge 0 -and $PhyType -le 64 -and $names.ContainsKey([int]$PhyType)) { return $names[[int]$PhyType] }
    return "--"
}

function Get-WlanAuthenticationName {
    param([long]$Algorithm)

    # DOT11_AUTH_ALGORITHM in wlantypes.h, named the way Windows Settings shows them.
    $names = @{ 1 = "Open"; 2 = "Shared"; 3 = "WPA-Enterprise"; 4 = "WPA-Personal"; 5 = "WPA-None"; 6 = "WPA2-Enterprise"; 7 = "WPA2-Personal"; 8 = "WPA3-Enterprise 192-bit"; 9 = "WPA3-Personal"; 10 = "OWE"; 11 = "WPA3-Enterprise"; 12 = "PQC 802.1X" }
    if ($Algorithm -ge 0 -and $Algorithm -le 64 -and $names.ContainsKey([int]$Algorithm)) { return $names[[int]$Algorithm] }
    return "--"
}

function Get-WlanCipherName {
    param([long]$Algorithm)

    # DOT11_CIPHER_ALGORITHM in wlantypes.h.
    $names = @{ 0 = "None"; 1 = "WEP"; 2 = "TKIP"; 4 = "CCMP"; 5 = "WEP"; 6 = "BIP"; 8 = "GCMP"; 9 = "GCMP-256"; 10 = "CCMP-256"; 256 = "Group"; 257 = "WEP" }
    if ($Algorithm -ge 0 -and $Algorithm -le 512 -and $names.ContainsKey([int]$Algorithm)) { return $names[[int]$Algorithm] }
    return "--"
}

function ConvertFrom-WlanConnectionRecord {
    param($Record)

    $row = [ordered]@{
        InterfaceGuid = ""
        Description = ""
        Connected = $false
        LocationDenied = $false
        SSID = "--"
        Bssid = ""
        Signal = "--"
        Channel = "--"
        Band = "--"
        Authentication = "--"
        Encryption = "--"
        RadioType = "--"
        Speed = "--"
    }

    if ($null -ne $Record) {
        $guid = [guid]::Empty
        if ([guid]::TryParse([string]$Record.InterfaceGuid, [ref]$guid)) { $row.InterfaceGuid = $guid.ToString("B").ToUpperInvariant() }
        $row.Description = [string]$Record.Description
        # Error 5 means Windows location access is off for this app.
        $row.LocationDenied = ([int]$Record.ConnectionError -eq 5)

        if ([int]$Record.State -eq 1 -and [int]$Record.ConnectionError -eq 0) {
            $row.Connected = $true
            if (-not [string]::IsNullOrEmpty([string]$Record.Ssid)) { $row.SSID = [string]$Record.Ssid }
            $row.Bssid = [string]$Record.Bssid
            $row.Signal = "$([int]$Record.SignalQuality)%"

            $frequency = Get-WlanFrequencyInfo -FrequencyKhz ([double]$Record.CenterFrequencyKhz)
            if ($frequency.Channel -gt 0) {
                $row.Channel = [string]$frequency.Channel
                $row.Band = $frequency.Band
            } elseif ([int]$Record.ChannelNumber -gt 0) {
                $row.Channel = [string]$Record.ChannelNumber
                $row.Band = Get-WifiChannelBand -Channel $row.Channel
            }

            $row.Authentication = Get-WlanAuthenticationName -Algorithm $Record.AuthAlgorithm
            $row.Encryption = Get-WlanCipherName -Algorithm $Record.CipherAlgorithm
            $row.RadioType = Get-WlanPhyTypeName -PhyType $Record.PhyType
            if ([double]$Record.RxRateKbps -gt 0) {
                $row.Speed = ([math]::Round([double]$Record.RxRateKbps / 1000, 1)).ToString([System.Globalization.CultureInfo]::InvariantCulture) + " Mbps"
            }
        }
    }

    return [pscustomobject]$row
}

function ConvertFrom-WlanQueryResult {
    param($Result)

    $rows = @()
    $errorCode = 0
    if ($null -ne $Result) {
        $errorCode = [int]$Result.Error
        foreach ($record in @($Result.Interfaces)) {
            if ($null -ne $record) { $rows += ConvertFrom-WlanConnectionRecord -Record $record }
        }
    }

    return [pscustomobject]@{ Error = $errorCode; Interfaces = $rows }
}

function Select-WlanInterfaceRow {
    param(
        [object[]]$Rows,
        [string]$InterfaceGuid = ""
    )

    $list = @($Rows | Where-Object { $null -ne $_ })
    $wanted = [guid]::Empty
    if ([guid]::TryParse($InterfaceGuid, [ref]$wanted)) {
        foreach ($row in $list) {
            $rowGuid = [guid]::Empty
            if ([guid]::TryParse([string]$row.InterfaceGuid, [ref]$rowGuid) -and $rowGuid -eq $wanted) { return $row }
        }
        return $null
    }

    $connected = @($list | Where-Object { $_.Connected }) | Select-Object -First 1
    if ($connected) { return $connected }
    return ($list | Select-Object -First 1)
}

function ConvertFrom-WlanNetworkRecords {
    param(
        [object[]]$Networks,
        [object[]]$BssEntries
    )

    $hiddenName = "<hidden network>"
    $details = @{}
    foreach ($bss in @($BssEntries | Where-Object { $null -ne $_ })) {
        $ssid = [string]$bss.Ssid
        if ([string]::IsNullOrEmpty($ssid)) { $ssid = $hiddenName }
        $frequency = Get-WlanFrequencyInfo -FrequencyKhz ([double]$bss.CenterFrequencyKhz)
        if (-not $details.ContainsKey($ssid)) { $details[$ssid] = New-Object System.Collections.Generic.List[object] }
        $details[$ssid].Add([pscustomobject]@{
            SSID = $ssid
            BSSID = [string]$bss.Bssid
            Signal = "$([int]$bss.LinkQuality)%"
            Channel = if ($frequency.Channel -gt 0) { [string]$frequency.Channel } else { "" }
            Band = if ($frequency.Channel -gt 0) { $frequency.Band } else { "" }
            RadioType = Get-WlanPhyTypeName -PhyType $bss.PhyType
        })
    }

    # Windows lists a network once per profile, so entries with the same name and security are merged.
    $groups = [ordered]@{}
    foreach ($network in @($Networks | Where-Object { $null -ne $_ })) {
        $ssid = [string]$network.Ssid
        if ([string]::IsNullOrEmpty($ssid)) { $ssid = $hiddenName }
        $authentication = Get-WlanAuthenticationName -Algorithm $network.AuthAlgorithm
        $key = "$ssid|$authentication"
        if (-not $groups.Contains($key)) {
            $groups[$key] = @{
                SSID = $ssid
                Authentication = $authentication
                Encryption = Get-WlanCipherName -Algorithm $network.CipherAlgorithm
                Signal = 0
                ProfileName = ""
                RadioTypes = New-Object System.Collections.Generic.List[string]
            }
        }

        $group = $groups[$key]
        if ([int]$network.SignalQuality -gt $group.Signal) { $group.Signal = [int]$network.SignalQuality }
        if ([string]::IsNullOrEmpty($group.ProfileName) -and -not [string]::IsNullOrEmpty([string]$network.ProfileName)) {
            $group.ProfileName = [string]$network.ProfileName
        }
        foreach ($phyType in @($network.PhyTypes)) {
            $phyName = Get-WlanPhyTypeName -PhyType $phyType
            if ($phyName -ne "--" -and -not $group.RadioTypes.Contains($phyName)) { [void]$group.RadioTypes.Add($phyName) }
        }
    }

    $rows = @()
    foreach ($group in $groups.Values) {
        $bssDetails = if ($details.ContainsKey($group.SSID)) { @($details[$group.SSID].ToArray()) } else { @() }
        $radioTypes = @($group.RadioTypes.ToArray()) + @($bssDetails | ForEach-Object { $_.RadioType } | Where-Object { $_ -and $_ -ne "--" })
        $bssids = @($bssDetails | ForEach-Object { $_.BSSID } | Where-Object { $_ } | Sort-Object -Unique)
        $hasProfile = -not [string]::IsNullOrEmpty($group.ProfileName)
        $rows += [pscustomobject]@{
            SSID = $group.SSID
            Authentication = $group.Authentication
            Encryption = $group.Encryption
            Signal = if ($group.Signal -gt 0) { "$($group.Signal)%" } else { "--" }
            SignalValue = $group.Signal
            Channels = @($bssDetails | ForEach-Object { $_.Channel } | Where-Object { $_ } | Sort-Object { [int]$_ } -Unique)
            Bands = @($bssDetails | ForEach-Object { $_.Band } | Where-Object { $_ } | Sort-Object -Unique)
            RadioTypes = @($radioTypes | Where-Object { $_ } | Sort-Object -Unique)
            Bssids = $bssids
            BssidDetails = $bssDetails
            BssidCount = $bssids.Count
            HasProfile = $hasProfile
            ProfileName = if ($hasProfile) { $group.ProfileName } else { $null }
        }
    }

    $sorted = @($rows | Sort-Object -Property @{ Expression = "SignalValue"; Descending = $true }, @{ Expression = "SSID"; Descending = $false })
    return ,$sorted
}

function ConvertFrom-WlanScanResult {
    param($Result)

    $scans = @()
    if ($null -ne $Result) { $scans = @(@($Result.Scans) | Where-Object { $null -ne $_ }) }
    $chosen = @(@($scans | Where-Object { [int]$_.State -eq 1 }) + $scans) | Select-Object -First 1

    $output = [ordered]@{
        InterfaceGuid = ""
        Description = ""
        Networks = @()
        LocationDenied = $false
        Error = 0
    }
    if ($null -ne $Result) { $output.Error = [int]$Result.Error }
    if ($null -eq $chosen) { return [pscustomobject]$output }

    $guid = [guid]::Empty
    if ([guid]::TryParse([string]$chosen.InterfaceGuid, [ref]$guid)) { $output.InterfaceGuid = $guid.ToString("B").ToUpperInvariant() }
    $output.Description = [string]$chosen.Description
    $codes = @([int]$chosen.ScanError, [int]$chosen.NetworkError, [int]$chosen.BssError)
    $output.LocationDenied = $codes -contains 5
    if ($output.Error -eq 0) {
        # A failed scan request still leaves the last results readable.
        $listError = @([int]$chosen.NetworkError, [int]$chosen.BssError) | Where-Object { $_ -ne 0 } | Select-Object -First 1
        if ($listError) { $output.Error = [int]$listError }
    }
    $output.Networks = ConvertFrom-WlanNetworkRecords -Networks @($chosen.Networks) -BssEntries @($chosen.BssEntries)
    return [pscustomobject]$output
}

function Get-WlanInterfaceState {
    # Compiling would freeze the window, so until a worker has loaded the reader there's nothing to read.
    if (-not (Test-NativeNetworkType)) { return $null }
    try {
        return ConvertFrom-WlanQueryResult -Result ([NetForge.Wlan]::GetConnections())
    } catch {
        Write-OperationLog -Action "Read WLAN interface status" -Result "Warning" -Detail $_.Exception.Message
        return $null
    }
}

function Set-CachedWlanInterfaceState {
    param($State)

    if ($null -eq $State) { return }
    $script:CachedWlanInterfaceState = $State
    $script:CachedWlanInterfaceStateTimestamp = Get-Date
}

function Get-CachedWlanInterfaceState {
    param(
        [int]$MaxAgeSec = $script:WlanInterfaceCacheTtlSec,
        [switch]$CacheOnly
    )

    if ($null -ne $script:CachedWlanInterfaceState -and
        ((Get-Date) - $script:CachedWlanInterfaceStateTimestamp).TotalSeconds -lt $MaxAgeSec) {
        return $script:CachedWlanInterfaceState
    }

    if ($CacheOnly) { return $null }

    $state = Get-WlanInterfaceState
    Set-CachedWlanInterfaceState -State $state
    return $state
}

function Show-ConnectionStatusSnapshot {
    param([pscustomobject]$Snapshot)

    if ($null -eq $Snapshot -or -not $Snapshot.Success) {
        $message = if ($Snapshot -and $Snapshot.Message) { $Snapshot.Message } else { "No connection status result was returned." }
        Write-OperationLog -Action "Update connection status" -Result "Warning" -Detail $message
        return
    }

    $script:CachedAdapterList = @($Snapshot.Adapters)
    $script:CachedAdapterListTimestamp = Get-Date

    $wlanState = $null
    if ($null -ne $Snapshot.WlanResult) {
        $wlanState = ConvertFrom-WlanQueryResult -Result $Snapshot.WlanResult
        Set-CachedWlanInterfaceState -State $wlanState
    } elseif ($Snapshot.WlanError) {
        Write-OperationLog -Action "Read WLAN interface status" -Result "Warning" -Detail $Snapshot.WlanError
    }

    $activeAdapter = $Snapshot.Adapters |
        Where-Object { $_.Status -eq "Up" -and (Test-NetForgeAdapter -Adapter $_) } |
        Select-Object -First 1

    if ($null -eq $activeAdapter) {
        $script:connStatusDot.Background = $window.Resources["AccentRedBrush"]
        $script:txtConnStatus.Text = Get-UiString -Key "status.disconnected" -DefaultValue "Disconnected"
        $script:txtConnLocalIP.Text = "--"
        $script:txtConnGateway.Text = "--"
        $script:txtConnType.Text = "--"
        $script:pnlWifiInfo.Visibility = "Collapsed"
        return
    }

    $script:connStatusDot.Background = $window.Resources["AccentGreenBrush"]
    $script:txtConnStatus.Text = Get-UiString -Key "status.connected" -DefaultValue "Connected"

    $localIP = $Snapshot.IPv4Addresses | Where-Object { $_.InterfaceIndex -eq $activeAdapter.ifIndex } | Select-Object -First 1
    $script:txtConnLocalIP.Text = if ($localIP) { $localIP.IPAddress } else { "--" }

    $gateway = $Snapshot.DefaultRoutes | Where-Object { $_.InterfaceIndex -eq $activeAdapter.ifIndex } | Select-Object -First 1
    $script:txtConnGateway.Text = if ($gateway) { $gateway.NextHop } else { "--" }

    $connType = Get-AdapterConnectionKind -Adapter $activeAdapter
    $script:txtConnType.Text = $connType

    if ($connType -eq "WiFi") {
        $script:pnlWifiInfo.Visibility = "Visible"
        if ($null -eq $wlanState) { $wlanState = Get-CachedWlanInterfaceState -CacheOnly }
        Update-WifiInfo -State $wlanState -InterfaceGuid ([string]$activeAdapter.InterfaceGuid)
    } else {
        $script:pnlWifiInfo.Visibility = "Collapsed"
    }
}

function Complete-ConnectionStatusRefresh {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:ConnectionStatusRefreshRunning = $false

    if ($ErrorMessage) {
        Write-OperationLog -Action "Update connection status" -Result "Warning" -Detail $ErrorMessage
    } else {
        $snapshot = @($Result)[0]
        if ($snapshot -and $snapshot.NativeError) {
            # Auto-apply still runs, on the gateway alone.
            $script:NativeTypeUnavailable = $true
            Write-OperationLog -Action "Load native network readers" -Result "Warning" -Detail $snapshot.NativeError
        }
        Show-ConnectionStatusSnapshot -Snapshot $snapshot
    }
    Invoke-DeferredAutoApply

    if ($script:ConnectionStatusRefreshPending) {
        $script:ConnectionStatusRefreshPending = $false
        Update-ConnectionStatus
    }
}

function Update-ConnectionStatus {
    if ($script:ConnectionStatusRefreshRunning) {
        $script:ConnectionStatusRefreshPending = $true
        return
    }

    $script:ConnectionStatusRefreshRunning = $true
    $script:ConnectionStatusRefreshPending = $false

    $ps = [PowerShell]::Create()
    $ps.AddScript({
        param([string]$NativeSource, [string]$NativeLoader)

        try {
            $adapters = @(Get-NetAdapter -ErrorAction Stop | Sort-Object Name)
            $ipv4Addresses = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue)
            $defaultRoutes = @(Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue)
            $wlanResult = $null
            $wlanError = ""
            $nativeError = ""

            try {
                . ([scriptblock]::Create($NativeLoader))
            } catch {
                $nativeError = $_.Exception.Message
            }

            # 9 is NdisPhysicalMediumNative802_11.
            if (-not $nativeError -and @($adapters | Where-Object { $_.Status -eq "Up" -and [int]$_.NdisPhysicalMedium -eq 9 }).Count -gt 0) {
                try {
                    $wlanResult = [NetForge.Wlan]::GetConnections()
                } catch {
                    $wlanError = $_.Exception.Message
                }
            }

            return [pscustomobject]@{
                Success = $true
                Message = ""
                Adapters = $adapters
                IPv4Addresses = $ipv4Addresses
                DefaultRoutes = $defaultRoutes
                WlanResult = $wlanResult
                WlanError = $wlanError
                NativeError = $nativeError
            }
        } catch {
            return [pscustomobject]@{
                Success = $false
                Message = $_.Exception.Message
                Adapters = @()
                IPv4Addresses = @()
                DefaultRoutes = @()
                WlanResult = $null
                WlanError = ""
                NativeError = ""
            }
        }
    }).AddArgument($script:NativeNetworkSource).AddArgument($script:NativeNetworkTypeLoader) | Out-Null

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-ConnectionStatusRefresh'
}

function Update-WifiInfo {
    param(
        $State = (Get-CachedWlanInterfaceState),
        [string]$InterfaceGuid = ""
    )

    try {
        $wifiInfo = $null
        if ($null -ne $State) { $wifiInfo = Select-WlanInterfaceRow -Rows @($State.Interfaces) -InterfaceGuid $InterfaceGuid }
        if ($null -eq $wifiInfo) { $wifiInfo = ConvertFrom-WlanConnectionRecord -Record $null }
        if ($wifiInfo.LocationDenied) {
            Show-WifiLocationNotice -Denied $true
        } elseif ($wifiInfo.Connected) {
            Show-WifiLocationNotice -Denied $false
        }
        $script:txtWifiSSID.Text = if ($wifiInfo.LocationDenied) { Get-UiString -Key "label.ssidUnavailable" -DefaultValue "SSID unavailable" } else { $wifiInfo.SSID }
        $script:txtWifiSignal.Text = $wifiInfo.Signal
        $script:txtWifiChannel.Text = $wifiInfo.Channel
        $script:txtWifiBand.Text = $wifiInfo.Band
        $script:txtWifiAuth.Text = $wifiInfo.Authentication
        $script:txtWifiSpeed.Text = $wifiInfo.Speed

        $signalNum = 0
        if ($wifiInfo.Signal -match '(\d+)') { $signalNum = [int]$Matches[1] }
        if ($signalNum -ge 70) {
            $script:txtWifiSignal.Foreground = $window.Resources["AccentGreenBrush"]
        } elseif ($signalNum -ge 40) {
            $script:txtWifiSignal.Foreground = $window.Resources["AccentOrangeBrush"]
        } else {
            $script:txtWifiSignal.Foreground = $window.Resources["AccentRedBrush"]
        }
    } catch {
        Write-OperationLog -Action "Update WiFi info" -Result "Warning" -Detail $_.Exception.Message
    }
}

function Get-WifiSignalBrush {
    param([string]$Signal)

    $signalNum = 0
    if ($Signal -match '(\d+)') { $signalNum = [int]$Matches[1] }
    if ($signalNum -ge 70) { return $window.Resources["AccentGreenBrush"] }
    if ($signalNum -ge 40) { return $window.Resources["AccentOrangeBrush"] }
    return $window.Resources["AccentRedBrush"]
}

function Get-WifiChannelBand {
    param([string]$Channel)

    $channelNumber = 0
    if (-not [int]::TryParse(([string]$Channel).Trim(), [ref]$channelNumber)) { return "--" }
    if ($channelNumber -le 14) { return "2.4 GHz" }
    if ($channelNumber -lt 180) { return "5 GHz" }
    return "6 GHz"
}

function Get-WifiChannelUtilization {
    param([object[]]$Networks)

    $channels = @{}
    foreach ($network in @($Networks)) {
        $details = @($network.BssidDetails)
        if ($details.Count -eq 0 -and $network.Channels) {
            foreach ($channel in @($network.Channels)) {
                $details += [pscustomobject]@{
                    BSSID = ""
                    Channel = [string]$channel
                    Signal = $network.Signal
                    Band = Get-WifiChannelBand -Channel $channel
                    SSID = $network.SSID
                }
            }
        }

        foreach ($detail in $details) {
            $channel = ([string]$detail.Channel).Trim()
            if ([string]::IsNullOrWhiteSpace($channel)) { continue }
            $band = if ([string]::IsNullOrWhiteSpace([string]$detail.Band)) { Get-WifiChannelBand -Channel $channel } else { [string]$detail.Band }
            $key = "$band|$channel"
            if (-not $channels.ContainsKey($key)) {
                $channels[$key] = [pscustomobject]@{
                    Channel = $channel
                    Band = $band
                    BssidCount = 0
                    StrongestSignal = 0
                    SSIDs = New-Object System.Collections.Generic.List[string]
                    BSSIDs = New-Object System.Collections.Generic.List[string]
                }
            }

            $row = $channels[$key]
            $row.BssidCount = [int]$row.BssidCount + 1
            $ssid = if ([string]::IsNullOrWhiteSpace([string]$detail.SSID)) { [string]$network.SSID } else { [string]$detail.SSID }
            if (-not [string]::IsNullOrWhiteSpace($ssid) -and -not $row.SSIDs.Contains($ssid)) { [void]$row.SSIDs.Add($ssid) }
            $bssid = [string]$detail.BSSID
            if (-not [string]::IsNullOrWhiteSpace($bssid) -and -not $row.BSSIDs.Contains($bssid)) { [void]$row.BSSIDs.Add($bssid) }
            $signalValue = 0
            if ([string]$detail.Signal -match '(\d+)') { $signalValue = [int]$Matches[1] }
            if ($signalValue -gt $row.StrongestSignal) { $row.StrongestSignal = $signalValue }
        }
    }

    $rows = @($channels.Values | Sort-Object Band, { [int]$_.Channel })
    return ,$rows
}

function Format-WifiSpectrumReport {
    param([object[]]$ChannelRows)

    $rows = @($ChannelRows)
    if ($rows.Count -eq 0) {
        return "No WiFi channel data available. Run Scan Networks to build channel utilization."
    }

    $sb = New-Object System.Text.StringBuilder
    $sb.AppendLine("Channel utilization from visible BSSIDs") | Out-Null
    $sb.AppendLine("Channel  Band     BSSIDs  Strongest  SSIDs") | Out-Null
    $sb.AppendLine("-------  -------  ------  ---------  -----") | Out-Null
    foreach ($row in $rows) {
        $ssidText = (@($row.SSIDs) -join ", ")
        if ($ssidText.Length -gt 42) { $ssidText = $ssidText.Substring(0, 39) + "..." }
        $signal = if ($row.StrongestSignal -gt 0) { "$($row.StrongestSignal)%" } else { "--" }
        $sb.AppendLine(("{0,7}  {1,-7}  {2,6}  {3,9}  {4}" -f $row.Channel, $row.Band, $row.BssidCount, $signal, $ssidText)) | Out-Null
        if (@($row.BSSIDs).Count -gt 0) {
            $bssidText = (@($row.BSSIDs) -join ", ")
            $sb.AppendLine(("         BSSID: {0}" -f $bssidText)) | Out-Null
        }
    }

    return $sb.ToString()
}

function Get-WifiBadgeElement {
    param(
        [string]$Text,
        [string]$ThemeKey
    )

    $brush = $window.Resources["${ThemeKey}Brush"]
    $color = $window.Resources[$ThemeKey]
    $bgColor = [System.Windows.Media.Color]::FromArgb(48, $color.R, $color.G, $color.B)

    $border = New-Object System.Windows.Controls.Border
    $border.CornerRadius = "4"
    $border.Padding = "6,2"
    $border.Margin = "8,0,0,0"
    $border.VerticalAlignment = "Center"
    $border.Background = New-Object System.Windows.Media.SolidColorBrush($bgColor)

    $textBlock = New-Object System.Windows.Controls.TextBlock
    $textBlock.Text = $Text
    $textBlock.FontSize = 10
    $textBlock.Foreground = $brush
    $border.Child = $textBlock

    return $border
}

function Get-WifiNetworkListItem {
    param($Network)

    $item = New-Object System.Windows.Controls.StackPanel
    $item.Orientation = "Vertical"
    $item.Tag = $Network

    $headerPanel = New-Object System.Windows.Controls.StackPanel
    $headerPanel.Orientation = "Horizontal"

    $signalText = New-Object System.Windows.Controls.TextBlock
    $signalText.Text = if ($Network.Signal) { "[$($Network.Signal)]" } else { "[--]" }
    $signalText.Foreground = Get-WifiSignalBrush -Signal $Network.Signal
    $signalText.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
    $signalText.FontSize = 12
    $signalText.Margin = "0,0,8,0"
    $signalText.VerticalAlignment = "Center"

    $ssidText = New-Object System.Windows.Controls.TextBlock
    $ssidText.Text = $Network.SSID
    $ssidText.FontSize = 13
    $ssidText.FontWeight = "Medium"
    $ssidText.Foreground = $window.Resources["TextPrimaryBrush"]

    $authThemeKey = if ($Network.Authentication -match "Open") { "AccentOrange" } else { "AccentBlue" }
    $profileThemeKey = if ($Network.HasProfile) { "AccentGreen" } else { "TextMuted" }
    $profileText = if ($Network.HasProfile) { Get-UiString -Key "badge.saved" -DefaultValue "Saved" } else { Get-UiString -Key "badge.new" -DefaultValue "New" }

    $headerPanel.Children.Add($signalText) | Out-Null
    $headerPanel.Children.Add($ssidText) | Out-Null
    $headerPanel.Children.Add((Get-WifiBadgeElement -Text $Network.Authentication -ThemeKey $authThemeKey)) | Out-Null
    $headerPanel.Children.Add((Get-WifiBadgeElement -Text $profileText -ThemeKey $profileThemeKey)) | Out-Null

    $detailsText = New-Object System.Windows.Controls.TextBlock
    $channels = if ($Network.Channels -and $Network.Channels.Count -gt 0) { $Network.Channels -join ", " } else { "--" }
    $bands = if ($Network.Bands -and $Network.Bands.Count -gt 0) { $Network.Bands -join ", " } else { "--" }
    $detailsText.Text = "$($Network.Encryption) | $bands | Ch $channels | $($Network.BssidCount) BSSID(s)"
    $detailsText.FontSize = 11
    $detailsText.Foreground = $window.Resources["TextSecondaryBrush"]
    $detailsText.Margin = "22,4,0,0"

    $item.Children.Add($headerPanel) | Out-Null
    $item.Children.Add($detailsText) | Out-Null

    return $item
}

function Show-WifiActionState {
    $hasSelection = $null -ne $script:lstWifiNetworks.SelectedItem
    $script:btnWifiConnect.IsEnabled = $hasSelection -and (-not $script:WifiScanRunning)
    $script:btnWifiDisconnect.IsEnabled = -not $script:WifiScanRunning
}

function Show-WifiSelection {
    $selected = $script:lstWifiNetworks.SelectedItem
    if ($null -eq $selected) {
        $script:pnlWifiDetails.Visibility = "Collapsed"
        Show-WifiActionState
        return
    }

    $network = $selected.Tag
    $script:pnlWifiDetails.Visibility = "Visible"
    $script:txtWifiDetailSsid.Text = $network.SSID
    $script:txtWifiDetailProfile.Text = if ($network.HasProfile) { "Saved Windows profile" } else { "No saved profile" }
    $script:txtWifiDetailSecurity.Text = "$($network.Authentication) / $($network.Encryption)"
    $script:txtWifiDetailSignal.Text = $network.Signal
    $script:txtWifiDetailSignal.Foreground = Get-WifiSignalBrush -Signal $network.Signal

    $radio = if ($network.RadioTypes -and $network.RadioTypes.Count -gt 0) { $network.RadioTypes -join ", " } else { "--" }
    $bands = if ($network.Bands -and $network.Bands.Count -gt 0) { $network.Bands -join ", " } else { "--" }
    $channels = if ($network.Channels -and $network.Channels.Count -gt 0) { $network.Channels -join ", " } else { "--" }
    $script:txtWifiDetailRadio.Text = "$radio / $bands"
    $script:txtWifiDetailBssids.Text = "Channels $channels / $($network.BssidCount)"

    $needsPassword = (-not $network.HasProfile) -and ($network.Authentication -notmatch "Open")
    $script:txtWifiPassword.IsEnabled = $needsPassword
    if (-not $needsPassword) {
        $script:txtWifiPassword.Password = ""
    }

    Show-WifiActionState
}

function Show-WifiNetworkList {
    param(
        [object[]]$Networks,
        [string]$InterfaceName,
        [string]$Message
    )

    $script:lstWifiNetworks.Items.Clear()
    $script:WifiNetworks = @($Networks)
    $script:WifiInterfaceName = $InterfaceName

    foreach ($network in $script:WifiNetworks) {
        $script:lstWifiNetworks.Items.Add((Get-WifiNetworkListItem -Network $network)) | Out-Null
    }

    if ($script:txtWifiSpectrumOutput) {
        $script:txtWifiSpectrumOutput.Text = Format-WifiSpectrumReport -ChannelRows (Get-WifiChannelUtilization -Networks $script:WifiNetworks)
    }

    $interfaceLabel = if ($script:WifiInterfaceName) { $script:WifiInterfaceName } else { "default WiFi interface" }
    if ($script:WifiNetworks.Count -gt 0) {
        $script:txtWifiScanSummary.Text = "Found $($script:WifiNetworks.Count) network(s) on $interfaceLabel."
        Update-Status "WiFi scan found $($script:WifiNetworks.Count) network(s)" -Type Success
    } elseif ($Message) {
        $script:txtWifiScanSummary.Text = $Message
        Update-Status $Message -Type Warning
    } else {
        $script:txtWifiScanSummary.Text = "No WiFi networks found."
        Update-Status "No WiFi networks found" -Type Warning
    }

    $script:pnlWifiDetails.Visibility = "Collapsed"
    Show-WifiActionState
}

function Get-AdapterNameByInterfaceGuid {
    param([string]$InterfaceGuid)

    $wanted = [guid]::Empty
    if (-not [guid]::TryParse($InterfaceGuid, [ref]$wanted)) { return $null }
    foreach ($adapter in @(Get-CachedNetAdapterList)) {
        $adapterGuid = [guid]::Empty
        if ([guid]::TryParse([string]$adapter.InterfaceGuid, [ref]$adapterGuid) -and $adapterGuid -eq $wanted) { return [string]$adapter.Name }
    }
    return $null
}

function Open-LocationPrivacySettings {
    try {
        Start-Process "ms-settings:privacy-location"
        Write-OperationLog -Action "Open location settings" -Result "Succeeded"
    } catch {
        Write-OperationLog -Action "Open location settings" -Result "Failed" -Detail $_.Exception.Message
        Update-Status ((Get-UiString -Key "status.locationSettingsFailed" -DefaultValue "Couldn't open Windows location settings: {0}") -f $_.Exception.Message) -Type Error
    }
}

function Show-WifiLocationNotice {
    # A scan always knows. A connection only knows when it's connected, so anything else leaves the notice as it was.
    param([object]$Denied)

    if ($null -ne $Denied) { $script:WifiLocationDenied = [bool]$Denied }
    if ($null -eq $script:pnlWifiLocationNotice) { return }
    $script:pnlWifiLocationNotice.Visibility = if ($script:WifiLocationDenied) { "Visible" } else { "Collapsed" }
}

function Get-WlanScanMessage {
    param($Scan)

    if ($null -eq $Scan) { return "" }
    if ($Scan.LocationDenied) {
        return Get-UiString -Key "message.wifiLocationOff" -DefaultValue "Windows location access is off, so Windows won't list nearby WiFi networks or the connected network name."
    }
    if ([int]$Scan.Error -ne 0) {
        return "WiFi scan failed: " + (New-Object System.ComponentModel.Win32Exception([int]$Scan.Error)).Message
    }
    if ([string]::IsNullOrEmpty([string]$Scan.InterfaceGuid)) {
        return Get-UiString -Key "message.wifiNoInterface" -DefaultValue "No WiFi adapter was found."
    }
    return ""
}

function Complete-WifiNetworkScan {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:WifiScanRunning = $false
    $script:btnWifiRefresh.IsEnabled = $true

    $scan = @($Result)[0]
    if (-not $ErrorMessage -and $scan.Success) {
        $converted = ConvertFrom-WlanScanResult -Result $scan.Result
        Show-WifiLocationNotice -Denied $converted.LocationDenied
        $interfaceName = Get-AdapterNameByInterfaceGuid -InterfaceGuid $converted.InterfaceGuid
        Show-WifiNetworkList -Networks $converted.Networks -InterfaceName $interfaceName -Message (Get-WlanScanMessage -Scan $converted)
    } else {
        $reason = if ($ErrorMessage) { $ErrorMessage } else { $scan.Message }
        Show-WifiNetworkList -Networks @() -InterfaceName $null -Message "WiFi scan failed: $reason"
    }
    Show-WifiActionState
    Invoke-DeferredAutoApply
}

function Invoke-WifiNetworkScan {
    if ($script:WifiScanRunning) { return }

    $script:WifiScanRunning = $true
    $script:btnWifiRefresh.IsEnabled = $false
    $script:btnWifiConnect.IsEnabled = $false
    $script:btnWifiDisconnect.IsEnabled = $false
    $script:txtWifiScanSummary.Text = "Scanning nearby WiFi networks..."
    Update-Status "Scanning WiFi networks..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param([string]$NativeSource, [string]$NativeLoader)

        try {
            . ([scriptblock]::Create($NativeLoader))
            ,([pscustomobject]@{
                Success = $true
                Result = [NetForge.Wlan]::Scan(4000)
                Message = ""
            })
        } catch {
            ,([pscustomobject]@{
                Success = $false
                Result = $null
                Message = $_.Exception.Message
            })
        }
    }).AddArgument($script:NativeNetworkSource).AddArgument($script:NativeNetworkTypeLoader)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-WifiNetworkScan'
}

function Complete-WifiConnect {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    $script:btnWifiRefresh.IsEnabled = $true
    Show-WifiActionState

    $outcome = @($Result)[0]
    if (-not $ErrorMessage -and $outcome.Success) {
        $script:txtWifiPassword.Password = ""
        Update-Status $outcome.Message -Type Success
        Update-ConnectionStatus
        Invoke-WifiNetworkScan
        return
    }

    $reason = if ($ErrorMessage) { $ErrorMessage } else { $outcome.Message }
    Update-Status "WiFi connect failed: $reason" -Type Error
    Show-MessageBox -Message "Failed to connect to WiFi network:`n$reason" -Title "WiFi Connect Failed" -Icon Error
}

function Invoke-WifiConnect {
    $selected = $script:lstWifiNetworks.SelectedItem
    if ($null -eq $selected) {
        Show-MessageBox -Message "Please select a WiFi network first." -Title "No Network Selected" -Icon Warning
        return
    }

    $network = $selected.Tag
    if ($network.SSID -eq "<hidden network>") {
        Show-MessageBox -Message "Hidden networks cannot be connected from scan results because the SSID is not advertised." -Title "Hidden Network" -Icon Warning
        return
    }

    $wifiKey = $script:txtWifiPassword.Password
    if ((-not $network.HasProfile) -and ($network.Authentication -notmatch "Open") -and [string]::IsNullOrWhiteSpace($wifiKey)) {
        Show-MessageBox -Message "Enter the WiFi password or choose a network that already has a saved Windows profile." -Title "Password Required" -Icon Warning
        return
    }

    $script:btnWifiConnect.IsEnabled = $false
    $script:btnWifiRefresh.IsEnabled = $false
    Update-Status "Connecting to WiFi network '$($network.SSID)'..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($ssid, $profileName, $hasProfile, $authentication, $encryption, $wifiKey, $interfaceName)

        function ConvertTo-XmlText {
            param([string]$Text)
            return [System.Security.SecurityElement]::Escape($Text)
        }

        function Get-WlanSecurityProfile {
            param(
                [string]$Authentication,
                [string]$Encryption,
                [string]$KeyMaterial
            )

            if ($Authentication -match "Open") {
                return @{
                    Authentication = "open"
                    Encryption = "none"
                    SharedKey = ""
                }
            }

            if ($Authentication -match "WEP") {
                throw "WEP profile generation is not supported. Import a saved Windows WLAN profile first."
            }

            $authValue = "WPA2PSK"
            if ($Authentication -match "WPA3") {
                $authValue = "WPA3SAE"
            } elseif ($Authentication -match "WPA2") {
                $authValue = "WPA2PSK"
            } elseif ($Authentication -match "WPA") {
                $authValue = "WPAPSK"
            }

            $encryptionValue = "AES"
            if ($Encryption -match "TKIP") {
                $encryptionValue = "TKIP"
            } elseif ($Encryption -match "none") {
                $encryptionValue = "none"
            }

            return @{
                Authentication = $authValue
                Encryption = $encryptionValue
                SharedKey = @"
                <sharedKey>
                    <keyType>passPhrase</keyType>
                    <protected>false</protected>
                    <keyMaterial>$(ConvertTo-XmlText $KeyMaterial)</keyMaterial>
                </sharedKey>
"@
            }
        }

        function Get-WlanProfileXml {
            param(
                [string]$Ssid,
                [string]$Authentication,
                [string]$Encryption,
                [string]$KeyMaterial
            )

            $security = Get-WlanSecurityProfile -Authentication $Authentication -Encryption $Encryption -KeyMaterial $KeyMaterial
            $escapedSsid = ConvertTo-XmlText $Ssid
            return @"
<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
    <name>$escapedSsid</name>
    <SSIDConfig>
        <SSID>
            <name>$escapedSsid</name>
        </SSID>
    </SSIDConfig>
    <connectionType>ESS</connectionType>
    <connectionMode>manual</connectionMode>
    <MSM>
        <security>
            <authEncryption>
                <authentication>$($security.Authentication)</authentication>
                <encryption>$($security.Encryption)</encryption>
                <useOneX>false</useOneX>
            </authEncryption>
$($security.SharedKey)
        </security>
    </MSM>
</WLANProfile>
"@
        }

        try {
            $targetProfile = if ($profileName) { $profileName } else { $ssid }
            $output = @()

            if (-not $hasProfile) {
                $xml = Get-WlanProfileXml -Ssid $ssid -Authentication $authentication -Encryption $encryption -KeyMaterial $wifiKey
                $tempFile = Join-Path $env:TEMP ("NetForge_WiFi_{0}.xml" -f ([guid]::NewGuid().ToString("N")))
                try {
                    Set-Content -LiteralPath $tempFile -Value $xml -Encoding UTF8

                    $addArgs = @("wlan", "add", "profile", "filename=$tempFile", "user=current")
                    if ($interfaceName) { $addArgs += "interface=$interfaceName" }
                    $output += netsh @addArgs 2>&1
                    $addExit = $LASTEXITCODE
                } finally {
                    Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
                }

                if ($addExit -ne 0) {
                    throw ($output | Out-String)
                }
            }

            $connectArgs = @("wlan", "connect", "name=$targetProfile", "ssid=$ssid")
            if ($interfaceName) { $connectArgs += "interface=$interfaceName" }
            $output += netsh @connectArgs 2>&1
            $connectExit = $LASTEXITCODE
            $outputText = $output | Out-String

            if ($connectExit -ne 0 -or $outputText -match "failed|error|There is no profile") {
                throw $outputText
            }

            ,([pscustomobject]@{
                Success = $true
                Message = "Connection request sent for '$ssid'."
                Output = $outputText
            })
        } catch {
            ,([pscustomobject]@{
                Success = $false
                Message = $_.Exception.Message
                Output = ""
            })
        }
    }).AddArgument($network.SSID).AddArgument($network.ProfileName).AddArgument([bool]$network.HasProfile).AddArgument($network.Authentication).AddArgument($network.Encryption).AddArgument($wifiKey).AddArgument($script:WifiInterfaceName)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-WifiConnect' -FinishOnCloseSeconds 10
}

function Remove-WifiProfileFiles {
    # A connection that is cut off can leave its profile file, Wi-Fi password included, in the temp folder.
    param([int]$OlderThanMinutes = 0)

    Get-ChildItem -Path (Join-Path $env:TEMP "NetForge_WiFi_*.xml") -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -le (Get-Date).AddMinutes(-$OlderThanMinutes) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

function Complete-WifiDisconnect {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    Show-WifiActionState

    $outcome = @($Result)[0]
    if (-not $ErrorMessage -and $outcome.Success) {
        Update-Status $outcome.Message -Type Success
        Update-ConnectionStatus
        Invoke-WifiNetworkScan
        return
    }

    $reason = if ($ErrorMessage) { $ErrorMessage } else { $outcome.Message }
    Update-Status "WiFi disconnect failed: $reason" -Type Error
    Show-MessageBox -Message "Failed to disconnect WiFi:`n$reason" -Title "WiFi Disconnect Failed" -Icon Error
}

function Invoke-WifiDisconnect {
    $script:btnWifiDisconnect.IsEnabled = $false
    Update-Status "Disconnecting WiFi..."

    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param($interfaceName)

        try {
            $netshArgs = @("wlan", "disconnect")
            if ($interfaceName) { $netshArgs += "interface=$interfaceName" }
            $output = netsh @netshArgs 2>&1 | Out-String
            $exitCode = $LASTEXITCODE
            if ($exitCode -ne 0 -or $output -match "failed|error") {
                throw $output
            }

            ,([pscustomobject]@{
                Success = $true
                Message = "WiFi disconnect request sent."
            })
        } catch {
            ,([pscustomobject]@{
                Success = $false
                Message = $_.Exception.Message
            })
        }
    }).AddArgument($script:WifiInterfaceName)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-WifiDisconnect'
}

function Complete-PublicIpLookup {
    param($Result, [string]$ErrorMessage, [hashtable]$State)

    if ($script:btnShowPublicIP) { $script:btnShowPublicIP.IsEnabled = $true }
    $info = @($Result)[0]
    if ($ErrorMessage -or -not $info) {
        $script:txtConnPublicIP.Text = "Error"
        Write-OperationLog -Action "PublicIPLookup" -Result "Error" -Detail $ErrorMessage
    } elseif ($info.Success) {
        $script:CachedPublicIP = $info.IP
        $script:txtConnPublicIP.Text = $info.IP
        Write-OperationLog -Action "PublicIPLookup" -Result "Success" -Detail "Endpoint=$($info.Endpoint)"
        Set-EndpointPolicyStatus -Message "Last public-IP endpoint: $($info.Endpoint)."
    } else {
        $script:txtConnPublicIP.Text = "Error"
        Write-OperationLog -Action "PublicIPLookup" -Result "Error" -Detail "Endpoint=$($info.Endpoint); $($info.Error)"
        Set-EndpointPolicyStatus -Message "Public-IP lookup failed. Last endpoint: $($info.Endpoint)."
    }
}

# Runs only when the user asks for it (Show public IP), so starting NetForge contacts no outside service.
function Update-PublicIP {
    if (-not $script:PublicIpLookupEnabled) {
        $script:CachedPublicIP = $null
        if ($script:txtConnPublicIP) {
            $script:txtConnPublicIP.Text = "Disabled"
        }
        $offMessage = Get-UiString -Key "message.publicIpLookupOff" -DefaultValue "Public IP lookup is off in the endpoint policy on the Diagnostics tab. Nothing was sent."
        Set-EndpointPolicyStatus -Message $offMessage
        Update-Status $offMessage -Type Warning
        Write-OperationLog -Action "PublicIPLookup" -Result "Skipped" -Detail "Public IP lookup disabled by endpoint policy."
        return
    }

    if ($script:btnShowPublicIP) { $script:btnShowPublicIP.IsEnabled = $false }
    if ($script:txtConnPublicIP) {
        $script:txtConnPublicIP.Text = Get-UiString -Key "message.checking" -DefaultValue "Checking..."
    }

    $endpointList = @(Get-PublicIpEndpointList | Where-Object { Test-HttpsEndpointUri -Uri $_ })
    $ps = [PowerShell]::Create()
    $null = $ps.AddScript({
        param(
            [string[]]$EndpointList,
            [string]$AppVersion
        )

        # A WebClient waits 100 seconds for a server that doesn't answer, and holds up closing the app.
        Add-Type -AssemblyName System.Net.Http
        $client = New-Object System.Net.Http.HttpClient
        $client.Timeout = [TimeSpan]::FromSeconds(5)
        [void]$client.DefaultRequestHeaders.UserAgent.TryParseAdd("NetForge/$AppVersion")
        $lastEndpoint = ""
        $lastError = ""
        foreach ($endpoint in $EndpointList) {
            $lastEndpoint = $endpoint
            try {
                $ip = $client.GetStringAsync($endpoint).GetAwaiter().GetResult().Trim()
                return [pscustomobject]@{
                    Success = $true
                    IP = $ip
                    Endpoint = $endpoint
                    Error = ""
                }
            } catch {
                $reason = $_.Exception.GetBaseException()
                $lastError = if ($reason -is [System.Threading.Tasks.TaskCanceledException]) { "No answer within 5 seconds." } else { $reason.Message }
            }
        }

        return [pscustomobject]@{
            Success = $false
            IP = "Error"
            Endpoint = $lastEndpoint
            Error = $lastError
        }
    }).AddArgument($endpointList).AddArgument($script:AppVersion)

    Start-BackgroundWork -PowerShell $ps -OnCompleted 'Complete-PublicIpLookup' -IntervalMilliseconds 500
}

