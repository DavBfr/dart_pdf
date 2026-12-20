import 'dart:convert';
import 'dart:typed_data';

import '../../document.dart';
import '../../format/array.dart';
import '../../format/base.dart';
import '../../format/dict.dart';
import '../../format/dict_stream.dart';
import '../../format/indirect.dart';
import '../../format/name.dart';
import '../../format/num.dart';
import '../../format/object_base.dart';
import '../../format/stream.dart';
import '../../format/string.dart';
import '../object.dart';

class PdfaAttachedFile {
  PdfaAttachedFile({
    required this.name,
    required this.data,
    this.subType = '/text/xml',
    // ignore: non_constant_identifier_names
    @Deprecated('Use afRelationship instead') String? AFRelationship,
    String afRelationship = '/Alternative',
    this.description,
    this.modDate,
  }) : afRelationship = AFRelationship ?? afRelationship;

  final String name;
  final String data;
  final String afRelationship;
  final String subType;
  final String? description;
  final DateTime? modDate;
}

class PdfaAttachedFiles {
  PdfaAttachedFiles(PdfDocument pdfDocument, List<PdfaAttachedFile> files) {
    for (final file in files) {
      _files.add(
        _AttachedFileSpec(
          pdfDocument,
          _AttachedFile(
            pdfDocument,
            file.name,
            file.data,
            file.subType,
            modDate: file.modDate,
          ),
          file.afRelationship,
          description: file.description,
        ),
      );
    }
    _names = _AttachedFileNames(pdfDocument, _files);
    pdfDocument.pdfNames;
    pdfDocument.catalog.attached = this;
  }

  final List<_AttachedFileSpec> _files = [];
  late final _AttachedFileNames _names;

  bool get isNotEmpty => _files.isNotEmpty;

  PdfDict catalogNames() {
    return PdfDict({'/EmbeddedFiles': _names.ref()});
  }

  PdfArray catalogAF() {
    final tmp = <PdfIndirect>[];
    for (var spec in _files) {
      tmp.add(spec.ref());
    }
    return PdfArray(tmp);
  }
}

class _AttachedFileNames extends PdfObject<PdfDict> {
  _AttachedFileNames(PdfDocument pdfDocument, this._files)
    : super(pdfDocument, params: PdfDict());
  final List<_AttachedFileSpec> _files;

  @override
  void prepare() {
    super.prepare();
    params['/Names'] = PdfArray(
      _files.map((spec) => _PdfRaw(spec._file.fileName, spec)).toList(),
    );
  }
}

class _AttachedFileSpec extends PdfObject<PdfDict> {
  _AttachedFileSpec(
    PdfDocument pdfDocument,
    this._file,
    this.relationship, {
    this.description,
  }) : super(pdfDocument, params: PdfDict());

  final _AttachedFile _file;
  final String relationship;
  final String? description;

  @override
  void prepare() {
    super.prepare();

    params['/Type'] = const PdfName('/Filespec');
    params['/F'] = PdfString(Uint8List.fromList(_file.fileName.codeUnits));
    params['/UF'] = PdfString(Uint8List.fromList(_file.fileName.codeUnits));
    final desc = description;
    if (desc != null) {
      params['/Desc'] = PdfString.fromString(desc);
    }
    params['/EF'] = PdfDict({'/F': _file.ref(), '/UF': _file.ref()});

    params['/AFRelationship'] = PdfName(relationship);
  }
}

class _AttachedFile extends PdfObject<PdfDictStream> {
  _AttachedFile(
    PdfDocument pdfDocument,
    this.fileName,
    this.content,
    this.subType, {
    this.modDate,
  }) : super(
         pdfDocument,
         params: PdfDictStream(compress: false, encrypt: false),
       );

  final String fileName;
  final String content;
  final String subType;
  final DateTime? modDate;

  @override
  void prepare() {
    super.prepare();

    final utf8Bytes = Uint8List.fromList(utf8.encode(content));
    final effectiveModDate = modDate ?? DateTime.now();

    params['/Type'] = const PdfName('/EmbeddedFile');
    params['/Subtype'] = PdfName(subType);
    params['/Params'] = PdfDict({
      '/Size': PdfNum(utf8Bytes.length),
      '/ModDate': PdfString.fromDate(effectiveModDate),
    });

    params.data = utf8Bytes;
  }
}

class _PdfRaw extends PdfDataType {
  const _PdfRaw(this.name, this.spec);

  final String name;
  final _AttachedFileSpec spec;

  @override
  void output(PdfObjectBase o, PdfStream s, [int? indent]) {
    s.putString('($name) ${spec.ref()}');
  }
}
