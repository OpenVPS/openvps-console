import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xterm/xterm.dart';

const apiBase = 'https://api.openvps.dev/v1';
const store = FlutterSecureStorage();
const privacyUrl = 'https://openvps.dev/privacy-policy';
const termsUrl = 'https://openvps.dev/terms-of-service';
const brand = Color(0xFFFF9A00);
const ink = Color(0xFF101014);
const card = Color(0xFF1B1B22);

Future<void> openUrl(String u) => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);

Widget legalLinks() => Wrap(alignment: WrapAlignment.center, children: [
      TextButton(onPressed: () => openUrl(privacyUrl), child: const Text('Privacy policy')),
      TextButton(onPressed: () => openUrl(termsUrl), child: const Text('Terms of service')),
    ]);

bool isVps(Map m) => '${m['serviceType']}'.toLowerCase() == 'vps';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
        title: 'OpenVPS',
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(seedColor: brand, brightness: Brightness.dark)
              .copyWith(primary: brand, onPrimary: Colors.black, surface: ink),
          scaffoldBackgroundColor: ink,
          appBarTheme: const AppBarTheme(backgroundColor: ink, surfaceTintColor: Colors.transparent),
          cardTheme: CardThemeData(color: card, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          inputDecorationTheme: InputDecorationTheme(border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
        ),
        home: const Lock(child: Gate()),
      );
}

class Lock extends StatefulWidget {
  final Widget child;
  const Lock({super.key, required this.child});
  @override
  State<Lock> createState() => _LockState();
}

class _LockState extends State<Lock> with WidgetsBindingObserver {
  final auth = LocalAuthentication();
  bool locked = false, ready = false, busy = false;
  DateTime? pausedAt;
  String? msg;
  int gen = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.read(key: 'bio_lock').then((v) {
      setState(() { locked = v == '1'; ready = true; });
      if (locked) unlock();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) async {
    if (busy) return;
    if (st == AppLifecycleState.paused) pausedAt = DateTime.now();
    if (st == AppLifecycleState.resumed && pausedAt != null) {
      final away = DateTime.now().difference(pausedAt!);
      pausedAt = null;
      if (away.inSeconds > 30 && await store.read(key: 'bio_lock') == '1') {
        setState(() => locked = true);
        unlock();
      }
    }
  }

  Future<void> unlock() async {
    if (busy) return;
    busy = true;
    try {
      final ok = await auth.authenticate(localizedReason: 'Unlock OpenVPS');
      if (ok && mounted) setState(() { locked = false; msg = null; });
    } catch (e) {
      if (mounted) setState(() => msg = '$e');
    } finally {
      busy = false;
    }
  }

  Future<void> reset() async {
    await store.delete(key: 'bio_lock');
    await store.delete(key: 'api_key');
    setState(() { locked = false; gen++; });
  }

  @override
  Widget build(BuildContext c) {
    if (!ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Stack(children: [
      KeyedSubtree(key: ValueKey(gen), child: widget.child),
      if (locked)
        Positioned.fill(
          child: Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Image.asset('assets/icon.png', width: 72, height: 72),
                  const SizedBox(height: 16),
                  const Text('OpenVPS is locked', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                  if (msg != null) Padding(padding: const EdgeInsets.all(8), child: Text(msg!, textAlign: TextAlign.center)),
                  const SizedBox(height: 16),
                  FilledButton.icon(onPressed: unlock, icon: const Icon(Icons.fingerprint), label: const Text('Unlock')),
                  TextButton(onPressed: reset, child: const Text('Sign out and remove lock')),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

class Api {
  final String key;
  Api(this.key);
  Future<dynamic> get(String path) async {
    final r = await http.get(Uri.parse('$apiBase$path'),
        headers: {'Authorization': 'Bearer $key'});
    final body = jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode != 200) {
      throw Exception(body['error']?['message'] ?? 'HTTP ${r.statusCode}');
    }
    return body['data'] ?? body;
  }
}

class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  String? key;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    store.read(key: 'api_key').then((v) => setState(() {
          key = v;
          loading = false;
        }));
  }

  @override
  Widget build(BuildContext c) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (key == null) {
      return LoginScreen(onKey: (k) async {
        await store.write(key: 'api_key', value: k);
        setState(() => key = k);
      });
    }
    return ServersScreen(
        api: Api(key!),
        onLogout: () async {
          await store.delete(key: 'api_key');
          setState(() => key = null);
        });
  }
}

class LoginScreen extends StatefulWidget {
  final Future<void> Function(String) onKey;
  const LoginScreen({super.key, required this.onKey});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final ctl = TextEditingController();
  String? err;
  bool busy = false;
  Future<void> go() async {
    setState(() { busy = true; err = null; });
    try {
      final k = ctl.text.trim();
      await Api(k).get('/me'); // validate
      await widget.onKey(k);
    } catch (e) {
      setState(() => err = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.asset('assets/icon.png', width: 88, height: 88)),
                  const SizedBox(height: 16),
                  const Text('OpenVPS', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text('Console for your servers', style: TextStyle(color: Colors.white60)),
                  const SizedBox(height: 28),
                  TextField(
                      controller: ctl,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'API key', prefixIcon: Icon(Icons.vpn_key_outlined))),
                  const SizedBox(height: 6),
                  const Text(
                      'Create a key on openvps.dev (Profile, API) with: profile:read, services:read, services:credentials.',
                      style: TextStyle(fontSize: 12, color: Colors.white54)),
                  if (err != null)
                    Padding(padding: const EdgeInsets.all(8), child: Text(err!, style: const TextStyle(color: Colors.redAccent))),
                  const SizedBox(height: 16),
                  SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(onPressed: busy ? null : go, child: Text(busy ? 'Checking...' : 'Sign in'))),
                  const SizedBox(height: 16),
                  legalLinks(),
                ]),
              ),
            ),
          ),
        ),
      );
}

class ServersScreen extends StatefulWidget {
  final Api api;
  final VoidCallback onLogout;
  const ServersScreen({super.key, required this.api, required this.onLogout});
  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  late Future<List<dynamic>> f = load();
  Future<List<dynamic>> load() async {
    final d = await widget.api.get('/services?limit=100');
    return d is List ? d : (d['items'] ?? d['services'] ?? []) as List;
  }

  // Field names are not documented: try common ones, show raw JSON otherwise.
  String pick(Map m, List<String> keys) {
    for (final k in keys) {
      if (m[k] != null && '${m[k]}'.isNotEmpty) return '${m[k]}';
    }
    return '';
  }

  bool bio = false;
  @override
  void initState() {
    super.initState();
    store.read(key: 'bio_lock').then((v) => setState(() => bio = v == '1'));
  }

  Future<void> toggleBio() async {
    final m = ScaffoldMessenger.of(context);
    if (bio) {
      await store.delete(key: 'bio_lock');
      setState(() => bio = false);
      return;
    }
    try {
      final a = LocalAuthentication();
      if (!await a.isDeviceSupported()) {
        m.showSnackBar(const SnackBar(content: Text('This phone has no screen lock or biometrics set up')));
        return;
      }
      if (await a.authenticate(localizedReason: 'Turn on app lock')) {
        await store.write(key: 'bio_lock', value: '1');
        setState(() => bio = true);
      }
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget tile(BuildContext c, Map<String, dynamic> m) {
    final name = pick(m, ['serviceName', 'name', 'id']);
    final ip = pick(m, ['ipv4']);
    final st = pick(m, ['vpsStatus', 'status']);
    final up = st == 'running';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
            backgroundColor: brand.withOpacity(0.15), child: const Icon(Icons.dns_outlined, color: brand)),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(ip.isEmpty ? 'No IP yet' : ip),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.circle, size: 10, color: up ? Colors.greenAccent : Colors.orangeAccent),
          const SizedBox(width: 6),
          Text(st),
          const SizedBox(width: 8),
          const Icon(Icons.terminal),
        ]),
        onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ConnectScreen(host: ip, raw: m))),
      ),
    );
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(title: const Text('Servers'), actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => f = load())),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'bio') toggleBio();
              if (v == 'privacy') openUrl(privacyUrl);
              if (v == 'terms') openUrl(termsUrl);
              if (v == 'out') widget.onLogout();
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 'bio', checked: bio, child: const Text('Lock with biometrics')),
              const PopupMenuItem(value: 'privacy', child: Text('Privacy policy')),
              const PopupMenuItem(value: 'terms', child: Text('Terms of service')),
              const PopupMenuItem(value: 'out', child: Text('Sign out')),
            ],
          ),
        ]),
        body: FutureBuilder<List<dynamic>>(
          future: f,
          builder: (c, s) {
            if (s.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('${s.error}')));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final vps = [
              for (final e in s.data!)
                if (e is Map && isVps(e)) Map<String, dynamic>.from(e)
            ];
            if (vps.isEmpty) return const Center(child: Text('No VPS servers on this account'));
            return RefreshIndicator(
              onRefresh: () async => setState(() => f = load()),
              child: ListView(children: [for (final m in vps) tile(c, m)]),
            );
          },
        ),
      );
}

class ConnectScreen extends StatefulWidget {
  final String host;
  final Map<String, dynamic> raw;
  const ConnectScreen({super.key, required this.host, required this.raw});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  late final host = TextEditingController(text: widget.host);
  late final port = TextEditingController(text: '${widget.raw['ssh_port'] ?? 22}');
  late final user = TextEditingController(text: '${widget.raw['ssh_username'] ?? 'root'}');
  late final pass = TextEditingController(text: (widget.raw['root_password'] ?? widget.raw['ssh_password'] ?? '').toString());
  final pkey = TextEditingController();
  Future<void> forgetKey() async {
    await store.delete(key: hostKeyId(host.text.trim(), int.tryParse(port.text) ?? 22));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved host key removed')));
  }

  @override
  Widget build(BuildContext c) {
    if (!isVps(widget.raw)) {
      return Scaffold(
          appBar: AppBar(title: const Text('SSH')),
          body: const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('This service is not a VPS, so there is no SSH terminal for it.'))));
    }
    return Scaffold(
        appBar: AppBar(title: const Text('SSH')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: host, decoration: const InputDecoration(labelText: 'Host')),
          TextField(controller: port, decoration: const InputDecoration(labelText: 'Port')),
          TextField(controller: user, decoration: const InputDecoration(labelText: 'User')),
          TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
          TextField(controller: pkey, maxLines: 3, decoration: const InputDecoration(labelText: 'or private key (PEM)')),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => TermScreen(
                host: host.text.trim(), port: int.tryParse(port.text) ?? 22,
                user: user.text.trim(), pass: pass.text, pem: pkey.text.trim(), vps: isVps(widget.raw)))),
            child: const Text('Connect'),
          ),
          TextButton(onPressed: forgetKey, child: const Text('Forget saved host key (use after reinstalling the server)')),
          ExpansionTile(title: const Text('API data for this service'),
              children: [SelectableText(const JsonEncoder.withIndent(' ').convert(safeRaw(widget.raw)))]),
        ]),
      );
  }
}

String hostKeyId(String host, int port) => 'hostkey:$host:$port';

String hex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(':');

// Never show the root password in the "API data" box.
Map safeRaw(Map m) => {for (final e in m.entries) e.key: ('${e.key}'.contains('password') && e.value != null) ? '********' : e.value};

class TermScreen extends StatefulWidget {
  final String host, user, pass, pem;
  final int port;
  final bool vps;
  const TermScreen({super.key, required this.host, required this.port, required this.user, required this.pass, required this.pem, required this.vps});
  @override
  State<TermScreen> createState() => _TermScreenState();
}

class _TermScreenState extends State<TermScreen> {
  final term = Terminal(maxLines: 10000);
  final ctl = TerminalController();
  SSHClient? client;
  SSHSession? shell;
  bool ctrl = false;

  @override
  void initState() {
    super.initState();
    connect();
  }

  void send(String s) => shell?.write(utf8.encode(s));

  // Ctrl is sticky: the next typed character is sent as a control code.
  String applyCtrl(String d) {
    if (!ctrl || d.isEmpty) return d;
    final c = d.codeUnitAt(0);
    String out = d;
    if (d.length == 1) {
      if (c >= 0x61 && c <= 0x7a) {
        out = String.fromCharCode(c - 0x60);
      } else if (c >= 0x41 && c <= 0x5a) {
        out = String.fromCharCode(c - 0x40);
      } else if (c == 0x20 || c == 0x40) {
        out = '\x00';
      } else if (c == 0x5b) {
        out = '\x1b';
      }
    }
    setState(() => ctrl = false);
    return out;
  }

  Future<void> connect() async {
    try {
      if (!widget.vps) {
        term.write('Refusing to connect: not a VPS service.\r\n');
        return;
      }
      term.write('Connecting to ${widget.host}:${widget.port}...\r\n');
      final sock = await SSHSocket.connect(widget.host, widget.port, timeout: const Duration(seconds: 15));
      client = SSHClient(sock,
          username: widget.user,
          onVerifyHostKey: (type, fp) async {
            // Trust on first use: remember the key, refuse if it changes later.
            final id = hostKeyId(widget.host, widget.port);
            final now = '$type ${hex(fp)}';
            final saved = await store.read(key: id);
            if (saved == null) {
              await store.write(key: id, value: now);
              term.write('New host. Saved key: $now\r\n');
              return true;
            }
            if (saved == now) return true;
            term.write('\r\nWARNING: the host key changed.\r\nSaved: $saved\r\nNow:   $now\r\nNot connecting. If you reinstalled the server, go back and tap "Forget saved host key".\r\n');
            return false;
          },
          onPasswordRequest: () => widget.pass,
          identities: widget.pem.isEmpty ? null : SSHKeyPair.fromPem(widget.pem));
      shell = await client!.shell(pty: SSHPtyConfig(width: term.viewWidth, height: term.viewHeight));
      term.onOutput = (d) => send(applyCtrl(d));
      term.onResize = (w, h, _, __) => shell!.resizeTerminal(w, h);
      shell!.stdout.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).listen(term.write);
      shell!.stderr.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).listen(term.write);
      await shell!.done;
      term.write('\r\n[closed]\r\n');
    } catch (e) {
      term.write('\r\nError: $e\r\n');
    }
  }

  Future<void> doCopy() async {
    final sel = ctl.selection;
    if (sel == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Long-press and drag to select text first')));
      return;
    }
    final text = term.buffer.getText(sel);
    await Clipboard.setData(ClipboardData(text: text));
    ctl.clearSelection();
  }

  Future<void> doPaste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null && d!.text!.isNotEmpty) term.paste(d.text!);
  }

  @override
  void dispose() {
    client?.close();
    super.dispose();
  }

  Widget key(String label, VoidCallback f, {bool active = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: SizedBox(
          height: 36,
          child: FilledButton.tonal(
            style: FilledButton.styleFrom(
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                backgroundColor: active ? Colors.orange : null,
                foregroundColor: active ? Colors.black : null),
            onPressed: f,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
        ),
      );

  Widget get keyBar => Container(
        color: Colors.black87,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            key('Esc', () => send('\x1b')),
            key('Tab', () => send('\t')),
            key('Ctrl', () => setState(() => ctrl = !ctrl), active: ctrl),
            key('\u2190', () => send('\x1b[D')),
            key('\u2191', () => send('\x1b[A')),
            key('\u2193', () => send('\x1b[B')),
            key('\u2192', () => send('\x1b[C')),
            key('Home', () => send('\x1b[H')),
            key('End', () => send('\x1b[F')),
            key('PgUp', () => send('\x1b[5~')),
            key('PgDn', () => send('\x1b[6~')),
            key('Del', () => send('\x1b[3~')),
            key('^C', () => send('\x03')),
            key('^D', () => send('\x04')),
            key('^X', () => send('\x18')),
            key('^O', () => send('\x0f')),
            key('^W', () => send('\x17')),
            key('^K', () => send('\x0b')),
            key('^U', () => send('\x15')),
            key('^R', () => send('\x12')),
            key('^Z', () => send('\x1a')),
            key('-', () => send('-')),
            key('/', () => send('/')),
            key('|', () => send('|')),
            key('~', () => send('~')),
            key('Copy', doCopy),
            key('Paste', doPaste),
          ]),
        ),
      );

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(title: Text('${widget.user}@${widget.host}')),
        body: SafeArea(
          child: Column(children: [
            Expanded(child: TerminalView(term, controller: ctl)),
            keyBar,
          ]),
        ),
      );
}
