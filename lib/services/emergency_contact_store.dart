import 'package:shared_preferences/shared_preferences.dart';

/// Someone to text or call after an SOS. Kept on this phone only.
class EmergencyContact {
  const EmergencyContact({required this.name, required this.phone});
  final String name;
  final String phone;
}

class EmergencyContactStore {
  static const _nameKey = 'sos.contactName';
  static const _phoneKey = 'sos.contactPhone';

  Future<EmergencyContact?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = prefs.getString(_phoneKey);
    if (phone == null || phone.isEmpty) return null;
    return EmergencyContact(name: prefs.getString(_nameKey) ?? phone, phone: phone);
  }

  Future<void> save(EmergencyContact? c) async {
    final prefs = await SharedPreferences.getInstance();
    if (c == null) {
      await prefs.remove(_nameKey);
      await prefs.remove(_phoneKey);
      return;
    }
    await prefs.setString(_nameKey, c.name);
    await prefs.setString(_phoneKey, c.phone);
  }
}
