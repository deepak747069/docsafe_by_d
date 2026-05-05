import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

void main() => runApp(const DocSafeApp());

const _brand = 'DocSafe by D';
const _storage = FlutterSecureStorage();
const _docPrefsKey = 'docsafe_documents_v1';
const _pinHashKey = 'pin_hash_v1';
const _aesKeyKey = 'aes_key_v1';
const _categories = [
  'Identity',
  'Vehicle',
  'Education',
  'Health',
  'Finance',
  'Property',
  'Family',
  'Other'
];

class DocSafeApp extends StatelessWidget {
  const DocSafeApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF175CD3);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: _brand,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        scaffoldBackgroundColor: const Color(0xFFF7F9FC),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        ),
      ),
      home: const GateScreen(),
    );
  }
}

class SafeDoc {
  final String id, name, category, encryptedPath, originalExtension, createdAt;
  final String? notes, personName, expiryDate;

  SafeDoc({
    required this.id,
    required this.name,
    required this.category,
    required this.encryptedPath,
    required this.originalExtension,
    required this.createdAt,
    this.notes,
    this.personName,
    this.expiryDate,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'encryptedPath': encryptedPath,
        'originalExtension': originalExtension,
        'createdAt': createdAt,
        'notes': notes,
        'personName': personName,
        'expiryDate': expiryDate,
      };

  factory SafeDoc.fromJson(Map<String, dynamic> json) => SafeDoc(
        id: json['id'],
        name: json['name'],
        category: json['category'],
        encryptedPath: json['encryptedPath'],
        originalExtension: json['originalExtension'],
        createdAt: json['createdAt'],
        notes: json['notes'],
        personName: json['personName'],
        expiryDate: json['expiryDate'],
      );
}

class VaultService {
  static Future<List<SafeDoc>> loadDocs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_docPrefsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    return list.map(SafeDoc.fromJson).toList();
  }

  static Future<void> saveDocs(List<SafeDoc> docs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_docPrefsKey, jsonEncode(docs.map((e) => e.toJson()).toList()));
  }

  static Future<String> _aesKey() async {
    var key = await _storage.read(key: _aesKeyKey);
    if (key == null) {
      final random = enc.SecureRandom(32).bytes;
      key = base64Encode(random);
      await _storage.write(key: _aesKeyKey, value: key);
    }
    return key;
  }

  static Future<File> encryptAndStore(Uint8List bytes, String ext) async {
    final key = enc.Key.fromBase64(await _aesKey());
    final iv = enc.IV.fromSecureRandom(16);
    final encrypted = enc.Encrypter(enc.AES(key)).encryptBytes(bytes, iv: iv);
    final dir = await getApplicationDocumentsDirectory();
    final vault = Directory('${dir.path}/vault');
    if (!await vault.exists()) await vault.create(recursive: true);
    final file = File('${vault.path}/${const Uuid().v4()}.safe');
    await file.writeAsBytes(utf8.encode(base64Encode(iv.bytes)) + [10] + encrypted.bytes);
    return file;
  }

  static Future<File> decryptToTemp(SafeDoc doc) async {
    final f = File(doc.encryptedPath);
    final data = await f.readAsBytes();
    final splitIndex = data.indexOf(10);
    final iv = enc.IV.fromBase64(utf8.decode(data.sublist(0, splitIndex)));
    final encryptedBytes = data.sublist(splitIndex + 1);
    final key = enc.Key.fromBase64(await _aesKey());
    final bytes = enc.Encrypter(enc.AES(key)).decryptBytes(enc.Encrypted(encryptedBytes), iv: iv);
    final temp = await getTemporaryDirectory();
    final cleanName = doc.name.replaceAll(RegExp(r'[^A-Za-z0-9_ -]'), '_');
    final out = File('${temp.path}/$cleanName.${doc.originalExtension}');
    await out.writeAsBytes(bytes, flush: true);
    return out;
  }

  static Future<void> deleteEncryptedFile(String path) async {
    final f = File(path);
    if (await f.exists()) await f.delete();
  }
}

String _hashPin(String pin) => sha256.convert(utf8.encode('docsafe_by_d::$pin')).toString();

class GateScreen extends StatefulWidget {
  const GateScreen({super.key});
  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  bool? hasPin;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await Future.delayed(const Duration(milliseconds: 500));
    hasPin = await _storage.read(key: _pinHashKey) != null;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (hasPin == null) return const SplashOnly();
    return hasPin! ? const LoginScreen() : const PinSetupScreen();
  }
}

class SplashOnly extends StatelessWidget {
  const SplashOnly({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF0B1220), Color(0xFF175CD3)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Image.asset('assets/logo.png', width: 118, height: 118),
          const SizedBox(height: 20),
          const Text(_brand, style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          const Text('Private Document Saver', style: TextStyle(color: Colors.white70, fontSize: 16)),
        ]),
      ),
    );
  }
}

class PinSetupScreen extends StatefulWidget {
  const PinSetupScreen({super.key});
  @override
  State<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends State<PinSetupScreen> {
  final p1 = TextEditingController();
  final p2 = TextEditingController();
  String? error;

  Future<void> _save() async {
    if (p1.text.length < 4 || p1.text.length > 8) {
      setState(() => error = 'PIN 4 to 8 digits ka hona chahiye.');
      return;
    }
    if (p1.text != p2.text) {
      setState(() => error = 'PIN match nahi ho raha.');
      return;
    }
    await _storage.write(key: _pinHashKey, value: _hashPin(p1.text));
    await VaultService._aesKey();
    if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) => AuthShell(
        title: 'Create secure PIN',
        subtitle: 'Aapke documents phone me encrypted rahenge.',
        child: Column(children: [
          TextField(controller: p1, keyboardType: TextInputType.number, obscureText: true, decoration: const InputDecoration(labelText: 'New PIN')),
          const SizedBox(height: 12),
          TextField(controller: p2, keyboardType: TextInputType.number, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm PIN')),
          if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.lock), label: const Text('Create Vault')),
        ]),
      );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final pin = TextEditingController();
  String? error;

  Future<void> _login() async {
    final saved = await _storage.read(key: _pinHashKey);
    if (saved == _hashPin(pin.text)) {
      if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeScreen()));
    } else {
      setState(() => error = 'Wrong PIN');
    }
  }

  Future<void> _bio() async {
    try {
      final auth = LocalAuthentication();
      final ok = await auth.authenticate(localizedReason: 'Unlock $_brand');
      if (ok && mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeScreen()));
    } catch (_) {
      setState(() => error = 'Biometric available nahi hai.');
    }
  }

  @override
  Widget build(BuildContext context) => AuthShell(
        title: 'Welcome back',
        subtitle: 'Unlock your private document locker.',
        child: Column(children: [
          TextField(controller: pin, keyboardType: TextInputType.number, obscureText: true, decoration: const InputDecoration(labelText: 'Enter PIN')),
          if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton(onPressed: _login, child: const Text('Unlock'))),
            const SizedBox(width: 12),
            IconButton.filledTonal(onPressed: _bio, icon: const Icon(Icons.fingerprint)),
          ]),
        ]),
      );
}

class AuthShell extends StatelessWidget {
  final String title, subtitle;
  final Widget child;
  const AuthShell({super.key, required this.title, required this.subtitle, required this.child});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Spacer(),
              Center(child: Image.asset('assets/logo.png', width: 100)),
              const SizedBox(height: 28),
              Text(title, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(subtitle, style: TextStyle(color: Colors.grey.shade700)),
              const SizedBox(height: 24),
              child,
              const Spacer(),
              const Center(child: Text('No cloud upload • No ads • Local-first', style: TextStyle(fontSize: 12))),
            ]),
          ),
        ),
      );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<SafeDoc> docs = [];
  String query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    docs = await VaultService.loadDocs();
    if (mounted) setState(() {});
  }

  int _count(String c) => docs.where((d) => d.category == c).length;

  @override
  Widget build(BuildContext context) {
    final filtered = docs.where((d) => d.name.toLowerCase().contains(query.toLowerCase()) || d.category.toLowerCase().contains(query.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text(_brand), actions: [IconButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())), icon: const Icon(Icons.settings_outlined))]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _addDocument, icon: const Icon(Icons.add), label: const Text('Add Document')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(18), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), gradient: const LinearGradient(colors: [Color(0xFF0B1220), Color(0xFF175CD3)])),
            child: Row(children: [
              Image.asset('assets/logo.png', width: 62),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Private vault', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text('${docs.length} documents saved locally', style: const TextStyle(color: Colors.white70)),
              ])),
            ]),
          ),
          const SizedBox(height: 16),
          TextField(onChanged: (v) => setState(() => query = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search document')),
          const SizedBox(height: 16),
          if (query.isEmpty) ...[
            const Text('Folders', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: _categories.map((c) => FolderCard(title: c, count: _count(c), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => FolderScreen(category: c))).then((_) => _load()))).toList(),
            ),
          ] else ...[
            Text('Search results (${filtered.length})', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            ...filtered.map((d) => DocTile(doc: d, onChanged: _load)),
          ],
          const SizedBox(height: 90),
        ]),
      ),
    );
  }

  Future<void> _addDocument() async {
    final source = await showModalBottomSheet<String>(context: context, builder: (_) => SafeArea(child: Wrap(children: [
      ListTile(leading: const Icon(Icons.camera_alt), title: const Text('Scan with Camera'), onTap: () => Navigator.pop(context, 'camera')),
      ListTile(leading: const Icon(Icons.photo_library), title: const Text('Pick from Gallery'), onTap: () => Navigator.pop(context, 'gallery')),
      ListTile(leading: const Icon(Icons.picture_as_pdf), title: const Text('Upload PDF/File'), onTap: () => Navigator.pop(context, 'file')),
    ])));
    if (source == null) return;

    Uint8List? bytes;
    String? ext;
    String suggestedName = 'Document';

    if (source == 'file') {
      final result = await FilePicker.platform.pickFiles(withData: true);
      if (result == null || result.files.single.bytes == null) return;
      final file = result.files.single;
      bytes = file.bytes!;
      ext = (file.extension ?? 'file').toLowerCase();
      suggestedName = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    } else {
      final picker = ImagePicker();
      final img = await picker.pickImage(source: source == 'camera' ? ImageSource.camera : ImageSource.gallery, imageQuality: 88);
      if (img == null) return;
      bytes = await img.readAsBytes();
      ext = img.path.split('.').last.toLowerCase();
      suggestedName = 'Photo Document';
    }

    final saved = await Navigator.push<SafeDoc>(context, MaterialPageRoute(builder: (_) => DocumentDetailsScreen(bytes: bytes!, extension: ext!, suggestedName: suggestedName)));
    if (saved != null) _load();
  }
}

class FolderCard extends StatelessWidget {
  final String title;
  final int count;
  final VoidCallback onTap;
  const FolderCard({super.key, required this.title, required this.count, required this.onTap});
  IconData get icon => {
        'Identity': Icons.badge_outlined,
        'Vehicle': Icons.directions_car_outlined,
        'Education': Icons.school_outlined,
        'Health': Icons.health_and_safety_outlined,
        'Finance': Icons.account_balance_wallet_outlined,
        'Property': Icons.home_work_outlined,
        'Family': Icons.groups_outlined,
      }[title] ?? Icons.folder_outlined;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 34, color: Theme.of(context).colorScheme.primary),
          const Spacer(),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          Text('$count documents', style: TextStyle(color: Colors.grey.shade600)),
        ]))),
      );
}

class DocumentDetailsScreen extends StatefulWidget {
  final Uint8List bytes;
  final String extension, suggestedName;
  const DocumentDetailsScreen({super.key, required this.bytes, required this.extension, required this.suggestedName});
  @override
  State<DocumentDetailsScreen> createState() => _DocumentDetailsScreenState();
}

class _DocumentDetailsScreenState extends State<DocumentDetailsScreen> {
  late final name = TextEditingController(text: widget.suggestedName);
  final person = TextEditingController();
  final notes = TextEditingController();
  String category = 'Identity';
  DateTime? expiry;

  Future<void> _save() async {
    if (name.text.trim().isEmpty) return;
    final encrypted = await VaultService.encryptAndStore(widget.bytes, widget.extension);
    final doc = SafeDoc(
      id: const Uuid().v4(),
      name: name.text.trim(),
      category: category,
      encryptedPath: encrypted.path,
      originalExtension: widget.extension,
      createdAt: DateTime.now().toIso8601String(),
      personName: person.text.trim().isEmpty ? null : person.text.trim(),
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
      expiryDate: expiry?.toIso8601String(),
    );
    final docs = await VaultService.loadDocs();
    docs.add(doc);
    await VaultService.saveDocs(docs);
    if (mounted) Navigator.pop(context, doc);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Save Document')),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Document name')),
          const SizedBox(height: 12),
          DropdownButtonFormField(value: category, decoration: const InputDecoration(labelText: 'Category'), items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setState(() => category = v!)),
          const SizedBox(height: 12),
          TextField(controller: person, decoration: const InputDecoration(labelText: 'Person name (optional)')),
          const SizedBox(height: 12),
          TextField(controller: notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          const SizedBox(height: 12),
          ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            leading: const Icon(Icons.event),
            title: Text(expiry == null ? 'Expiry date optional' : 'Expiry: ${expiry!.day}/${expiry!.month}/${expiry!.year}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final d = await showDatePicker(context: context, firstDate: DateTime.now().subtract(const Duration(days: 3650)), lastDate: DateTime(2100), initialDate: DateTime.now());
              if (d != null) setState(() => expiry = d);
            },
          ),
          const SizedBox(height: 20),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Encrypt & Save')),
        ]),
      );
}

class FolderScreen extends StatefulWidget {
  final String category;
  const FolderScreen({super.key, required this.category});
  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> {
  List<SafeDoc> docs = [];
  @override
  void initState() {
    super.initState();
    _load();
  }
  Future<void> _load() async {
    final all = await VaultService.loadDocs();
    docs = all.where((d) => d.category == widget.category).toList();
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.category)),
        body: docs.isEmpty
            ? const Center(child: Text('No documents yet'))
            : ListView(padding: const EdgeInsets.all(14), children: docs.map((d) => DocTile(doc: d, onChanged: _load)).toList()),
      );
}

class DocTile extends StatelessWidget {
  final SafeDoc doc;
  final VoidCallback onChanged;
  const DocTile({super.key, required this.doc, required this.onChanged});
  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: CircleAvatar(child: Icon(doc.originalExtension == 'pdf' ? Icons.picture_as_pdf : Icons.description_outlined)),
          title: Text(doc.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${doc.category} • ${DateTime.parse(doc.createdAt).day}/${DateTime.parse(doc.createdAt).month}/${DateTime.parse(doc.createdAt).year}'),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ViewerScreen(doc: doc))).then((_) => onChanged()),
          trailing: IconButton(icon: const Icon(Icons.share_outlined), onPressed: () async {
            final temp = await VaultService.decryptToTemp(doc);
            await Share.shareXFiles([XFile(temp.path)], text: 'Shared from $_brand');
          }),
        ),
      );
}

class ViewerScreen extends StatefulWidget {
  final SafeDoc doc;
  const ViewerScreen({super.key, required this.doc});
  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  File? temp;
  @override
  void initState() {
    super.initState();
    _decrypt();
  }
  Future<void> _decrypt() async {
    temp = await VaultService.decryptToTemp(widget.doc);
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) {
    final ext = widget.doc.originalExtension.toLowerCase();
    final isImage = ['jpg', 'jpeg', 'png', 'webp', 'heic'].contains(ext);
    return Scaffold(
      appBar: AppBar(title: Text(widget.doc.name), actions: [
        IconButton(icon: const Icon(Icons.share), onPressed: temp == null ? null : () => Share.shareXFiles([XFile(temp!.path)], text: 'Shared from $_brand')),
        PopupMenuButton<String>(onSelected: (v) async {
          if (v == 'open' && temp != null) await OpenFilex.open(temp!.path);
          if (v == 'delete') await _delete(context);
        }, itemBuilder: (_) => const [
          PopupMenuItem(value: 'open', child: Text('Open with another app')),
          PopupMenuItem(value: 'delete', child: Text('Delete document')),
        ]),
      ]),
      body: temp == null
          ? const Center(child: CircularProgressIndicator())
          : isImage
              ? InteractiveViewer(child: Center(child: Image.file(temp!)))
              : Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.picture_as_pdf, size: 76),
                  const SizedBox(height: 12),
                  Text('${widget.doc.originalExtension.toUpperCase()} document ready'),
                  const SizedBox(height: 16),
                  FilledButton.icon(onPressed: () => OpenFilex.open(temp!.path), icon: const Icon(Icons.open_in_new), label: const Text('Open / View')),
                ])),
    );
  }
  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(title: const Text('Delete document?'), content: const Text('This will remove the encrypted file from this phone.'), actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
    ]));
    if (ok != true) return;
    final all = await VaultService.loadDocs();
    all.removeWhere((d) => d.id == widget.doc.id);
    await VaultService.saveDocs(all);
    await VaultService.deleteEncryptedFile(widget.doc.encryptedPath);
    if (mounted) Navigator.pop(context);
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          Card(child: ListTile(leading: Image.asset('assets/logo.png', width: 42), title: const Text(_brand, style: TextStyle(fontWeight: FontWeight.bold)), subtitle: const Text('Free private local document saver'))),
          const SizedBox(height: 10),
          const Card(child: ListTile(leading: Icon(Icons.privacy_tip_outlined), title: Text('Privacy promise'), subtitle: Text('Documents stay on your phone. No cloud upload, no ads, no tracking.'))),
          Card(child: ListTile(leading: const Icon(Icons.info_outline), title: const Text('Important'), subtitle: const Text('Developer cannot recover your PIN or documents. Keep phone and backup safe.'))),
          Card(child: ListTile(leading: const Icon(Icons.lock_reset), title: const Text('Reset PIN / App data'), subtitle: const Text('For safety, reset feature is not included in this demo build.'))),
        ]),
      );
}
