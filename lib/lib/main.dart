import 'dart:async';
import 'dart:convert';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:xterm/xterm.dart';

const apiBase = 'https://api.openvps.dev/v1';
const store = FlutterSecureStorage();

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
        title: 'OpenVPS',
        theme: ThemeData.dark(useMaterial3: true),
        home: const Gate(),
      );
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
        appBar: AppBar(title: const Text('OpenVPS')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            const Text('Paste an API key (profile:read + services:read) from your OpenVPS profile page.'),
            const SizedBox(height: 12),
            TextField(controller: ctl, obscureText: true,
                decoration: const InputDecoration(labelText: 'API key', border: OutlineInputBorder())),
            if (err != null) Padding(padding: const EdgeInsets.all(8), child: Text(err!, style: const TextStyle(color: Colors.redAccent))),
            const SizedBox(height: 12),
            FilledButton(onPressed: busy ? null : go, child: Text(busy ? '...' : 'Sign in')),
          ]),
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

  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(title: const Text('Servers'), actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => f = load())),
          IconButton(icon: const Icon(Icons.logout), onPressed: widget.onLogout),
        ]),
        body: FutureBuilder<List<dynamic>>(
          future: f,
          builder: (c, s) {
            if (s.hasError) return Center(child: Text('${s.error}'));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            if (s.data!.isEmpty) return const Center(child: Text('No services'));
            return ListView(children: [
              for (final raw in s.data!)
                Builder(builder: (c) {
                  final m = Map<String, dynamic>.from(raw as Map);
                  final name = pick(m, ['serviceName', 'name', 'hostname', 'label', 'plan', 'id']);
                  final ip = pick(m, ['ip', 'ipv4', 'ip_address', 'public_ip', 'host']);
                  return ListTile(
                    title: Text(name.isEmpty ? 'service' : name),
                    subtitle: Text([ip, pick(m, ['vpsStatus', 'status'])].where((e) => e.isNotEmpty).join('  ·  ')),
                    trailing: const Icon(Icons.terminal),
                    onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ConnectScreen(host: ip, raw: m))),
                  );
                }),
            ]);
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
  @override
  Widget build(BuildContext c) => Scaffold(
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
                user: user.text.trim(), pass: pass.text, pem: pkey.text.trim()))),
            child: const Text('Connect'),
          ),
          ExpansionTile(title: const Text('API data for this service'),
              children: [SelectableText(const JsonEncoder.withIndent(' ').convert(widget.raw))]),
        ]),
      );
}

class TermScreen extends StatefulWidget {
  final String host, user, pass, pem;
  final int port;
  const TermScreen({super.key, required this.host, required this.port, required this.user, required this.pass, required this.pem});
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
      term.write('Connecting to ${widget.host}:${widget.port}...\r\n');
      final sock = await SSHSocket.connect(widget.host, widget.port, timeout: const Duration(seconds: 15));
      client = SSHClient(sock,
          username: widget.user,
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
