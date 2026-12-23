// serve: public/ on http://localhost:4321, with the clean URLs Vercel gives
// (/hr serves hr.html, /fr serves fr/index.html, unknown paths the 404).
// For looking at the site locally; never used in production.
//
//   dart run tool/serve.dart [port]

import 'dart:io';

const _types = {
  'html': 'text/html; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'xml': 'application/xml',
  'txt': 'text/plain; charset=utf-8',
  'png': 'image/png',
  'webp': 'image/webp',
  'jpg': 'image/jpeg',
  'woff': 'font/woff',
  'woff2': 'font/woff2',
};

Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 4321 : int.parse(args.first);
  // public/ beside this tool, wherever it is started from.
  Directory.current = File.fromUri(Platform.script).parent.parent;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('serve: http://localhost:$port');
  await for (final req in server) {
    var path = Uri.decodeComponent(req.uri.path);
    if (path.contains('..')) path = '/404';
    final candidates = [
      'public$path',
      'public$path.html',
      'public${path.endsWith('/') ? path : '$path/'}index.html',
    ];
    final file = candidates
        .map(File.new)
        .firstWhere((f) => f.existsSync(), orElse: () => File('public/404.html'));
    final status = file.path == 'public/404.html' && path != '/404' ? 404 : 200;
    final ext = file.path.split('.').last;
    req.response
      ..statusCode = status
      ..headers.set('content-type', _types[ext] ?? 'application/octet-stream')
      ..add(file.readAsBytesSync());
    await req.response.close();
  }
}
