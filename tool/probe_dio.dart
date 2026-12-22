import 'package:dio/dio.dart';

Future<void> main() async {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'http://127.0.0.1:3000',
      validateStatus: (_) => true,
    ),
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, h) {
        // ignore: avoid_print
        print('REQ ${o.method} ${o.uri}');
        // ignore: avoid_print
        print('HDR ${o.headers}');
        h.next(o);
      },
    ),
  );
  final res = await dio.get<dynamic>('/movie/home');
  // ignore: avoid_print
  print('STATUS ${res.statusCode}');
  // ignore: avoid_print
  print('DATA ${res.data}');
}
