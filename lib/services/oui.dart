import '../l10n.dart';

/// Device maker from the first half of the MAC address (OUI). A short list
/// of the brands common in Egyptian homes; unknown prefixes return null.
/// Phones that hide their real MAC ("private address") are detected too.
class Oui {
  static const _table = {
    // Apple
    'F0:18:98': 'Apple', 'AC:BC:32': 'Apple', '3C:22:FB': 'Apple', 'A4:83:E7': 'Apple', 'D0:81:7A': 'Apple',
    '28:CF:E9': 'Apple', '60:F8:1D': 'Apple', 'BC:D0:74': 'Apple', '8C:85:90': 'Apple', 'F4:0F:24': 'Apple',
    // Samsung
    '00:16:32': 'Samsung', '5C:0A:5B': 'Samsung', '8C:77:12': 'Samsung', 'A0:CB:FD': 'Samsung', 'FC:A1:3E': 'Samsung',
    'E8:50:8B': 'Samsung', '84:25:19': 'Samsung', 'B4:79:A7': 'Samsung', '30:96:FB': 'Samsung', 'D0:22:BE': 'Samsung',
    // Xiaomi / Redmi / POCO
    '64:09:80': 'Xiaomi', '28:6C:07': 'Xiaomi', '50:8F:4C': 'Xiaomi', '7C:1D:D9': 'Xiaomi', 'F8:A4:5F': 'Xiaomi',
    '34:CE:00': 'Xiaomi', '9C:99:A0': 'Xiaomi', 'AC:C1:EE': 'Xiaomi',
    // Huawei / Honor
    '00:E0:FC': 'Huawei', '48:46:FB': 'Huawei', '70:72:3C': 'Huawei', 'E0:24:7F': 'Huawei', '04:F9:38': 'Huawei',
    'AC:E2:15': 'Huawei', 'F4:C7:14': 'Huawei',
    // Oppo / Realme / OnePlus / Vivo
    'A4:3B:FA': 'Oppo', '2C:5B:B8': 'Oppo', 'E4:47:90': 'Oppo', '94:65:2D': 'OnePlus', '64:A2:F9': 'OnePlus',
    'DC:1D:30': 'Vivo', '3C:A6:16': 'Vivo',
    // Infinix / Tecno / itel (Transsion)
    '00:BD:3E': 'Transsion', '10:4F:58': 'Transsion',
    // PCs and network cards
    '00:1B:21': 'Intel', '3C:A9:F4': 'Intel', 'A4:C3:F0': 'Intel', '8C:16:45': 'Intel', 'F8:94:C2': 'Intel',
    '00:E0:4C': 'Realtek', '52:54:00': 'QEMU', '00:50:56': 'VMware', 'B8:27:EB': 'Raspberry Pi', 'DC:A6:32': 'Raspberry Pi',
    '00:23:24': 'Lenovo', '54:EE:75': 'Lenovo', 'E8:6A:64': 'Lenovo', '3C:52:82': 'HP', 'F4:39:09': 'HP', '00:1A:4B': 'HP',
    'B0:83:FE': 'Dell', 'F8:B1:56': 'Dell', '18:DB:F2': 'Dell', '00:24:1D': 'Gigabyte', '04:D4:C4': 'ASUS', '50:46:5D': 'ASUS',
    // TVs, consoles, IoT
    '00:09:DF': 'Vestel', '04:5D:4B': 'Sony', 'F8:46:1C': 'Sony', '00:04:1F': 'Sony', '7C:BB:8A': 'Nintendo',
    '28:18:78': 'Microsoft', 'CC:2D:E0': 'Routerboard', '00:17:88': 'Philips Hue', 'A8:51:AB': 'Apple TV',
    'CC:F7:35': 'Amazon', '44:65:0D': 'Amazon', '54:60:09': 'Google', 'F4:F5:D8': 'Google', '20:DF:B9': 'Google',
    '10:5A:17': 'Tuya', '68:57:2D': 'Tuya', 'D8:1F:12': 'Tuya', '24:0A:C4': 'Espressif', 'A4:CF:12': 'Espressif',
    '48:3F:DA': 'Espressif', 'EC:FA:BC': 'Espressif', '00:12:FB': 'Samsung TV', '38:01:95': 'Samsung TV',
    'A8:23:FE': 'LG', '10:F1:F2': 'LG', '64:CB:E9': 'LG', '00:E0:91': 'LG', 'C8:08:E9': 'LG',
    'FC:3F:FC': 'ZLT', 'E4:72:E2': 'Huawei', 'C8:3A:35': 'Tenda', '50:C7:BF': 'TP-Link', 'F4:F2:6D': 'TP-Link',
    '98:DA:C4': 'TP-Link', '1C:3B:F3': 'TP-Link', '34:E8:94': 'TP-Link', 'B0:4E:26': 'TP-Link',
    '6C:5A:B0': 'TP-Link', '28:EE:52': 'TP-Link', 'D8:0D:17': 'TP-Link', '9C:A2:F4': 'TP-Link',
    '00:1E:58': 'D-Link', 'C4:12:F5': 'D-Link', '00:26:5A': 'D-Link', 'CC:B2:55': 'D-Link',
    '78:44:76': 'Zioncom', 'E8:9F:80': 'Belkin', '00:0C:43': 'Ralink', '00:1D:0F': 'TP-Link',
    'D4:6E:0E': 'TP-Link', 'C0:25:E9': 'TP-Link', 'E0:B9:4D': 'Shenzhen', '00:9E:C8': 'Xiaomi',
  };

  /// Second hex digit 2, 6, A or E = locally administered ("private") MAC.
  static bool isRandom(String mac) {
    if (mac.length < 2) return false;
    return '26AE'.contains(mac[1].toUpperCase());
  }

  static String? vendor(String mac) {
    if (mac.length < 8) return null;
    if (isRandom(mac)) return null;
    return _table[mac.substring(0, 8).toUpperCase()];
  }

  /// Short label for the UI, or null when nothing is known.
  static String? label(String mac) {
    if (isRandom(mac)) return L('عنوان خاص (موبايل غالباً)', 'Private address (likely a phone)');
    return vendor(mac);
  }
}
