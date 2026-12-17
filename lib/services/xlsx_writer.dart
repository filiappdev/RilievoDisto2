import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';

class XlsxCellImage {
  final int col;
  final int row;
  final Uint8List bytes;
  final String ext; // 'png' | 'jpg'

  const XlsxCellImage({
    required this.col,
    required this.row,
    required this.bytes,
    required this.ext,
  });

  static String detectExt(Uint8List data) {
    if (data.length >= 4 &&
        data[0] == 0x89 &&
        data[1] == 0x50 &&
        data[2] == 0x4E &&
        data[3] == 0x47) {
      return 'png';
    }
    return 'jpg';
  }
}

class XlsxWorksheetData {
  final String name;
  final List<List<String>> rows;
  final List<double> colWidths;
  final Map<int, double> rowHeights;
  final List<XlsxCellImage> images;

  const XlsxWorksheetData({
    required this.name,
    required this.rows,
    required this.colWidths,
    this.rowHeights = const {},
    this.images = const [],
  });
}

String _xmlEscape(String str) {
  return str
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

String _sanitizeSheetName(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  if (cleaned.isEmpty) return 'Foglio';
  return cleaned.length > 31 ? cleaned.substring(0, 31) : cleaned;
}

String _colToLetter(int zeroBasedCol) {
  var c = zeroBasedCol;
  var letters = '';
  while (c >= 0) {
    letters = String.fromCharCode((c % 26) + 65) + letters;
    c = (c ~/ 26) - 1;
  }
  return letters;
}

Uint8List buildXlsxWorkbookBytes(List<XlsxWorksheetData> sheets) {
  final safeSheets = sheets.asMap().entries.map((entry) {
    final s = entry.value;
    final clean = _sanitizeSheetName(s.name);
    final duplicateCount = sheets
        .take(entry.key)
        .where((prev) => _sanitizeSheetName(prev.name) == clean)
        .length;
    final uniqueName = duplicateCount > 0 ? '${clean}_${entry.key + 1}' : clean;
    return XlsxWorksheetData(
      name: uniqueName.length > 31 ? uniqueName.substring(0, 31) : uniqueName,
      rows: s.rows,
      colWidths: s.colWidths,
      rowHeights: s.rowHeights,
      images: s.images,
    );
  }).toList();

  final archive = Archive();
  void addStrFile(String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  final hasAnyPng = safeSheets.any(
    (s) => s.images.any((i) => i.ext == 'png'),
  );
  final hasAnyJpg = safeSheets.any(
    (s) => s.images.any((i) => i.ext == 'jpg' || i.ext == 'jpeg'),
  );

  var globalImageCounter = 0;
  final sheetDrawings = <int, int>{};
  final mediaOverrides = <String>[];

  for (int idx = 0; idx < safeSheets.length; idx++) {
    final s = safeSheets[idx];
    if (s.images.isEmpty) continue;
    final drawingIdx = idx + 1;
    sheetDrawings[idx] = drawingIdx;
    mediaOverrides.add(
      '<Override PartName="/xl/drawings/drawing$drawingIdx.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>',
    );

    final relEntries = <String>[];
    final anchors = <String>[];
    final usedNames = <String, int>{};

    for (int imgIdx = 0; imgIdx < s.images.length; imgIdx++) {
      final img = s.images[imgIdx];
      globalImageCounter += 1;
      final ext = img.ext == 'png' ? 'png' : 'jpg';
      final mediaName = 'image$globalImageCounter.$ext';
      final rId = 'rId${imgIdx + 1}';

      archive.addFile(
        ArchiveFile('xl/media/$mediaName', img.bytes.length, img.bytes),
      );

      relEntries.add(
        '<Relationship Id="$rId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/$mediaName"/>',
      );

      final basePicName = 'img_r${img.row}_c${img.col}';
      final dup = (usedNames[basePicName] ?? 0) + 1;
      usedNames[basePicName] = dup;
      final picName = dup > 1 ? '${basePicName}_$dup' : basePicName;
      const pad = 25000;

      anchors.add(
        '<xdr:twoCellAnchor editAs="oneCell">'
        '<xdr:from><xdr:col>${img.col}</xdr:col><xdr:colOff>$pad</xdr:colOff><xdr:row>${img.row}</xdr:row><xdr:rowOff>$pad</xdr:rowOff></xdr:from>'
        '<xdr:to><xdr:col>${img.col}</xdr:col><xdr:colOff>1850000</xdr:colOff><xdr:row>${img.row}</xdr:row><xdr:rowOff>1250000</xdr:rowOff></xdr:to>'
        '<xdr:pic><xdr:nvPicPr><xdr:cNvPr id="${imgIdx + 2}" name="${_xmlEscape(picName)}"/><xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr>'
        '<xdr:blipFill><a:blip xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" r:embed="$rId"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
        '<xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic>'
        '<xdr:clientData/></xdr:twoCellAnchor>',
      );
    }

    addStrFile(
      'xl/drawings/_rels/drawing$drawingIdx.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${relEntries.join()}</Relationships>',
    );
    addStrFile(
      'xl/drawings/drawing$drawingIdx.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">${anchors.join()}</xdr:wsDr>',
    );
  }

  for (int idx = 0; idx < safeSheets.length; idx++) {
    final s = safeSheets[idx];
    final sheetIdx = idx + 1;
    final colsXml = s.colWidths
        .asMap()
        .entries
        .map(
          (e) =>
              '<col min="${e.key + 1}" max="${e.key + 1}" width="${e.value.toStringAsFixed(2)}" customWidth="1"/>',
        )
        .join();

    final rowsXml = s.rows.asMap().entries.map((rowEntry) {
      final rIdx = rowEntry.key;
      final row = rowEntry.value;
      final rowNum = rIdx + 1;
      final customHt = s.rowHeights[rIdx];
      final htAttr = customHt != null
          ? ' ht="${customHt.toStringAsFixed(1)}" customHeight="1"'
          : rIdx == 0
              ? ' ht="24" customHeight="1"'
              : ' ht="20" customHeight="1"';

      final cellsXml = row.asMap().entries.map((cEntry) {
        final cIdx = cEntry.key;
        final val = cEntry.value;
        final cellRef = '${_colToLetter(cIdx)}$rowNum';
        final styleId = rIdx == 0
            ? 1
            : (rIdx % 2 == 0)
                ? 3
                : 2;
        return '<c r="$cellRef" t="inlineStr" s="$styleId"><is><t xml:space="preserve">${_xmlEscape(val)}</t></is></c>';
      }).join();

      return '<row r="$rowNum"$htAttr>$cellsXml</row>';
    }).join();

    final drawingIdx = sheetDrawings[idx];
    final drawingXml = drawingIdx != null ? '<drawing r:id="rId1"/>' : '';

    addStrFile(
      'xl/worksheets/sheet$sheetIdx.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
      '<sheetFormatPr defaultRowHeight="20"/>'
      '<cols>$colsXml</cols>'
      '<sheetData>$rowsXml</sheetData>'
      '$drawingXml'
      '</worksheet>',
    );

    if (drawingIdx != null) {
      addStrFile(
        'xl/worksheets/_rels/sheet$sheetIdx.xml.rels',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing" Target="../drawings/drawing$drawingIdx.xml"/>'
        '</Relationships>',
      );
    }
  }

  final sheetOverrides = safeSheets
      .asMap()
      .entries
      .map(
        (e) =>
            '<Override PartName="/xl/worksheets/sheet${e.key + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      )
      .join();

  addStrFile(
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '${hasAnyJpg ? '<Default Extension="jpg" ContentType="image/jpeg"/>' : ''}'
    '${hasAnyPng ? '<Default Extension="png" ContentType="image/png"/>' : ''}'
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
    '$sheetOverrides'
    '${mediaOverrides.join()}'
    '</Types>',
  );

  addStrFile(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
    '</Relationships>',
  );

  final sheetTags = safeSheets
      .asMap()
      .entries
      .map(
        (e) =>
            '<sheet name="${_xmlEscape(e.value.name)}" sheetId="${e.key + 1}" r:id="rId${e.key + 1}"/>',
      )
      .join();
  final workbookRels = safeSheets
      .asMap()
      .entries
      .map(
        (e) =>
            '<Relationship Id="rId${e.key + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${e.key + 1}.xml"/>',
      )
      .join();
  final stylesRId = 'rId${safeSheets.length + 1}';

  addStrFile(
    'xl/workbook.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
    '<sheets>$sheetTags</sheets>'
    '</workbook>',
  );

  addStrFile(
    'xl/_rels/workbook.xml.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '$workbookRels'
    '<Relationship Id="$stylesRId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
    '</Relationships>',
  );

  addStrFile(
    'xl/styles.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<fonts count="2">'
    '<font><sz val="10"/><color rgb="FF1C1917"/><name val="Calibri"/></font>'
    '<font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
    '</fonts>'
    '<fills count="4">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFEA580C"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFF5F5F4"/></patternFill></fill>'
    '</fills>'
    '<borders count="2">'
    '<border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border>'
    '<left style="thin"><color rgb="FFD6D3D1"/></left>'
    '<right style="thin"><color rgb="FFD6D3D1"/></right>'
    '<top style="thin"><color rgb="FFD6D3D1"/></top>'
    '<bottom style="thin"><color rgb="FFD6D3D1"/></bottom>'
    '<diagonal/>'
    '</border>'
    '</borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="4">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>'
    '<xf numFmtId="0" fontId="0" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>'
    '</cellXfs>'
    '</styleSheet>',
  );

  final encoded = ZipEncoder().encode(archive);
  return Uint8List.fromList(encoded ?? const <int>[]);
}
