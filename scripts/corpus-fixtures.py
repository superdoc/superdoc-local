"""Generate deterministic synthetic additions to the review/image fixture."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo
import re

root = Path(__file__).resolve().parents[1]
with ZipFile(root / 'fixtures/Review with image.docx') as archive:
    base = {name: archive.read(name) for name in archive.namelist()}

footer = '<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:r><w:t>FIELDWORK RECORD · Synthetic review</w:t></w:r></w:p></w:ftr>'
numbering = '''<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:abstractNum w:abstractNumId="1"><w:multiLevelType w:val="singleLevel"/><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/><w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum>
<w:abstractNum w:abstractNumId="2"><w:multiLevelType w:val="singleLevel"/><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val="•"/><w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum>
<w:num w:numId="1"><w:abstractNumId w:val="1"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="2"/></w:num></w:numbering>'''
items = ''.join(f'<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="{number}"/></w:numPr></w:pPr><w:r><w:t>{text}</w:t></w:r></w:p>' for number, text in [(1,'Inspect the north gate'),(1,'Record the trail conditions'),(2,'Carry a map'),(2,'Bring drinking water')])
merged = '''<w:tbl><w:tblPr><w:tblW w:w="6000" w:type="dxa"/></w:tblPr><w:tblGrid><w:gridCol w:w="3000"/><w:gridCol w:w="3000"/></w:tblGrid>
<w:tr><w:tc><w:tcPr><w:gridSpan w:val="2"/><w:tcW w:w="6000" w:type="dxa"/></w:tcPr><w:p><w:r><w:t>Combined meeting area</w:t></w:r></w:p></w:tc></w:tr><w:tr><w:tc><w:tcPr><w:tcW w:w="3000" w:type="dxa"/></w:tcPr><w:p><w:r><w:t>East sector</w:t></w:r></w:p></w:tc><w:tc><w:tcPr><w:tcW w:w="3000" w:type="dxa"/></w:tcPr><w:p><w:r><w:t>West sector</w:t></w:r></w:p></w:tc></w:tr></w:tbl>'''
pages = ''.join(f'<w:p><w:r><w:br w:type="page"/></w:r></w:p><w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Route section {i}</w:t></w:r></w:p><w:p><w:r><w:t>Section {i} inspection notes remain with this document.</w:t></w:r></w:p>' for i in range(1,4))
for name, extra in [('Lists and footer', items), ('Merged table', merged), ('Multiple pages', pages), ('Lower page thread', pages)]:
    parts = dict(base)
    document = parts['word/document.xml'].decode().replace('<w:sectPr>', extra + '<w:sectPr><w:footerReference w:type="default" r:id="foot"/>')
    if name == 'Lower page thread':
        match = re.search(r'<w:p>(?:(?!</w:p>).)*<w:commentRangeStart[^>]*>(?:(?!</w:p>).)*</w:p>', document, re.S)
        if not match:
            raise ValueError('The synthetic comment anchor paragraph was not found')
        anchor = match.group(0)
        document = document.replace(anchor, '', 1).replace('<w:sectPr>', anchor + '<w:sectPr>', 1)
    parts['word/document.xml'] = document.encode()
    parts['word/footer1.xml'] = footer.encode()
    parts['word/numbering.xml'] = numbering.encode()
    rels = parts['word/_rels/document.xml.rels'].decode().replace('</Relationships>', '<Relationship Id="foot" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/><Relationship Id="nums" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/></Relationships>')
    parts['word/_rels/document.xml.rels'] = rels.encode()
    types = parts['[Content_Types].xml'].decode().replace('</Types>', '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/><Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/></Types>')
    parts['[Content_Types].xml'] = types.encode()
    with ZipFile(root / 'fixtures' / (name + '.docx'), 'w') as archive:
        for part, data in parts.items():
            archive.writestr(ZipInfo(part, (2026,12,16,12,0,0)), data, compress_type=ZIP_DEFLATED)
