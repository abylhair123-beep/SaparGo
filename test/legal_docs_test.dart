import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:turfirm/screens/legal_docs_screen.dart';

void main() {
  test('у каждого правового документа есть статичная страница сайта', () {
    for (final doc in LegalDocType.values) {
      final path = LegalDocs.path(doc);
      expect(LegalDocs.url(doc).toString(), 'https://sapargo.kz$path');
      expect(File('web${path}index.html').existsSync(), isTrue, reason: path);
    }
  });
}
