"""Create a public synthetic stress input without copying customer documents."""
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
root = Path(__file__).resolve().parents[1]
with ZipFile(root / 'fixtures/Review with image.docx') as z:
    parts = {n: z.read(n) for n in z.namelist()}
author = 'Alexandria Long Reviewer Name synthetic.reviewer@example.invalid'
paragraphs = []
comments = []
for i in range(1000):
    spans = []
    if i < 60:
        spans.append(f'<w:commentRangeStart w:id="{i+1}"/>')
        comments.append(f'<w:comment w:id="{i+1}" w:author="{author}" w:date="2026-12-16T12:00:00Z"><w:p><w:r><w:t>Synthetic thread {i+1}: confirm this repeated passage.</w:t></w:r></w:p></w:comment>')
    spans.append(f'<w:r><w:t xml:space="preserve">Synthetic passage {i+1}. </w:t></w:r>')
    for j in range(5):
        index = 100 + i*10 + j*2
        spans.append(f'<w:del w:id="{index}" w:author="{author}" w:date="2026-12-16T12:00:00Z"><w:r><w:delText>prior </w:delText></w:r></w:del>')
        spans.append(f'<w:ins w:id="{index+1}" w:author="{author}" w:date="2026-12-16T12:00:00Z"><w:r><w:t xml:space="preserve">updated </w:t></w:r></w:ins>')
    if i < 60: spans.append(f'<w:commentRangeEnd w:id="{i+1}"/><w:r><w:commentReference w:id="{i+1}"/></w:r>')
    paragraphs.append('<w:p>'+''.join(spans)+'</w:p>')
parts['word/document.xml'] = parts['word/document.xml'].replace(b'<w:sectPr>', ''.join(paragraphs).encode()+b'<w:sectPr>')
parts['word/comments.xml'] = parts['word/comments.xml'].replace(b'</w:comments>', ''.join(comments).encode()+b'</w:comments>')
# Non-body revisions exercise story-qualified targets.
for part in ['word/header1.xml']:
    parts[part] = parts[part].replace(b'</w:p>', f'<w:ins w:id="12000" w:author="{author}" w:date="2026-12-16T12:00:00Z"><w:r><w:t>Synthetic header revision</w:t></w:r></w:ins></w:p>'.encode(), 1)
parts['word/footer1.xml'] = f'<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:ins w:id="12000" w:author="{author}" w:date="2026-12-16T12:00:00Z"><w:r><w:t>Synthetic footer revision</w:t></w:r></w:ins></w:p></w:ftr>'.encode()
parts['word/document.xml'] = parts['word/document.xml'].replace(b'<w:sectPr>', b'<w:sectPr><w:footerReference w:type="default" r:id="dense-footer"/>')
parts['word/_rels/document.xml.rels'] = parts['word/_rels/document.xml.rels'].replace(b'</Relationships>', b'<Relationship Id="dense-footer" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/></Relationships>')
parts['[Content_Types].xml'] = parts['[Content_Types].xml'].replace(b'</Types>', b'<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/></Types>')
with ZipFile(root / 'fixtures/Dense review.docx', 'w') as z:
    for name, data in parts.items(): z.writestr(ZipInfo(name, (2026,12,16,12,0,0)), data, compress_type=ZIP_DEFLATED)
print('Generated synthetic dense review fixture')
