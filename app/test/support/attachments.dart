import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:modori/core/network/attachments.dart';

Future<T> withAttachments<T>(Future<T> Function() run, http.Client Function() create) {
  Future<Uint8List> read(Uri url, bool excerpt, int limit) async {
    final client=create();
    try {
      final request=http.Request('GET',url)..followRedirects=false;
      if(excerpt) request.headers['Range']='bytes=0-4095';
      final response=await client.send(request);
      if(response.statusCode!=200 && !(excerpt && response.statusCode==206)) throw const FormatException();
      final bytes=await response.stream.toBytes();
      if (bytes.length<=limit) return bytes;
      if(!excerpt) throw const FormatException();
      return bytes.sublist(0,limit);
    } finally {client.close();}
  }
  return runZoned(run,zoneValues:{AttachmentReader:read});
}
