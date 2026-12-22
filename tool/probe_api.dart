import 'dart:io';

Future<void> main() async {
  for (final host in ['127.0.0.1', 'localhost']) {
    try {
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse('http://$host:3000/movie/home'));
      final res = await req.close();
      final body = await res.transform(SystemEncoding().decoder).join();
      stdout.writeln('$host => ${res.statusCode} ${body.substring(0, 40)}');
      client.close();
    } catch (e) {
      stdout.writeln('$host => ERR $e');
    }
  }
}
