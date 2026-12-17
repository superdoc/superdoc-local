"""Build the synthetic review document from public OOXML primitives."""
from pathlib import Path
from struct import pack
from zlib import compress, crc32
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
PKG = "http://schemas.openxmlformats.org/package/2006/relationships"
DATE = "2026-12-16T12:00:00Z"


def revision(number, before, after):
    return (
        f'<w:del w:id="{100 + number}" w:author="Morgan" w:date="{DATE}">'
        f'<w:r><w:delText>{before}</w:delText></w:r></w:del>'
        f'<w:ins w:id="{200 + number}" w:author="Morgan" w:date="{DATE}">'
        f'<w:r><w:t>{after}</w:t></w:r></w:ins>'
    )


document = f'''<w:document xmlns:w="{W}" xmlns:r="{REL[:-1]}"><w:body>
<w:p><w:pPr><w:spacing w:before="280" w:after="180"/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="52"/><w:color w:val="233A2F"/></w:rPr><w:t>Field notes</w:t></w:r></w:p>
<w:p><w:pPr><w:spacing w:after="340"/></w:pPr><w:r><w:rPr><w:color w:val="53645B"/></w:rPr><w:t>Harbour trail restoration · Working draft</w:t></w:r></w:p>
<w:p><w:r><w:t xml:space="preserve">The first volunteer walk starts at </w:t></w:r>{revision(1, "8:00 a.m.", "9:00 a.m.")}</w:p>
<w:p><w:r><w:t xml:space="preserve">We will bring </w:t></w:r>{revision(2, "two", "five")}<w:r><w:t xml:space="preserve"> printed maps.</w:t></w:r></w:p>
<w:p><w:r><w:t xml:space="preserve">The check-in table closes at </w:t></w:r>{revision(3, "noon", "1:00 pm")}<w:r><w:t>.</w:t></w:r></w:p>
<w:p><w:pPr><w:spacing w:before="300" w:after="140"/></w:pPr><w:r><w:rPr><w:b/></w:rPr><w:t>Meeting points</w:t></w:r></w:p>
<w:tbl><w:tblPr><w:tblW w:w="6000" w:type="dxa"/><w:tblBorders><w:bottom w:val="single" w:sz="4" w:color="9CA89F"/></w:tblBorders></w:tblPr>
<w:tblGrid><w:gridCol w:w="3000"/><w:gridCol w:w="3000"/></w:tblGrid>
<w:tr><w:tc><w:tcPr><w:tcW w:w="3000" w:type="dxa"/><w:shd w:fill="E3EAE4"/></w:tcPr><w:p><w:r><w:t>Arrival</w:t></w:r></w:p></w:tc>
<w:tc><w:tcPr><w:tcW w:w="3000" w:type="dxa"/></w:tcPr><w:p><w:r><w:t>North gate</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
<w:p><w:pPr><w:spacing w:before="360" w:after="180"/></w:pPr>
<w:commentRangeStart w:id="0"/><w:r><w:t>Leave the south path clear for the ranger team.</w:t></w:r><w:commentRangeEnd w:id="0"/><w:r><w:commentReference w:id="0"/></w:r></w:p>
<w:sectPr><w:headerReference w:type="default" r:id="head"/><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1080" w:bottom="1080" w:left="1260" w:right="1260"/></w:sectPr>
</w:body></w:document>'''
parts = {
    "[Content_Types].xml": '''<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
<Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/>
<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>
</Types>''',
    "_rels/.rels": f'<Relationships xmlns="{PKG}"><Relationship Id="main" Type="{REL}officeDocument" Target="word/document.xml"/></Relationships>',
    "word/_rels/document.xml.rels": f'<Relationships xmlns="{PKG}"><Relationship Id="review" Type="{REL}comments" Target="comments.xml"/><Relationship Id="head" Type="{REL}header" Target="header1.xml"/></Relationships>',
    "word/document.xml": document,
    "word/comments.xml": f'<w:comments xmlns:w="{W}"><w:comment w:id="0" w:author="Morgan" w:initials="M" w:date="{DATE}"><w:p><w:r><w:t>Can we confirm this with the ranger team?</w:t></w:r></w:p></w:comment></w:comments>',
    "word/header1.xml": f'<w:hdr xmlns:w="{W}"><w:p><w:r><w:rPr><w:color w:val="53645B"/></w:rPr><w:t>FIELDWORK COLLECTIVE</w:t></w:r></w:p></w:hdr>',
}
def write_fixture(filename, contents):
    target = Path(__file__).resolve().parents[1] / "fixtures" / filename
    with ZipFile(target, "w") as archive:
        for name, data in contents.items():
            archive.writestr(ZipInfo(name, (2026, 12, 16, 12, 0, 0)), data, compress_type=ZIP_DEFLATED)


def marker_image():
    # A small original three-color marker for media preservation tests.
    def chunk(kind, data):
        return pack(">I", len(data)) + kind + data + pack(">I", crc32(kind + data))

    width, height = 240, 72
    row = bytes((35, 58, 47)) * 80 + bytes((121, 147, 126)) * 80 + bytes((227, 234, 228)) * 80
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", compress((b"\0" + row) * height)) + chunk(b"IEND", b""))


write_fixture("Review example.docx", parts)
image_drawing = """<w:p><w:r><w:drawing>
<wp:inline xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">
<wp:extent cx="762000" cy="228600"/><wp:docPr id="1" name="Fieldwork marker" descr="Three stripes in shades of green"/>
<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">
<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
<pic:nvPicPr><pic:cNvPr id="0" name="marker.png"/><pic:cNvPicPr/></pic:nvPicPr>
<pic:blipFill><a:blip r:embed="marker"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>
<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="762000" cy="228600"/></a:xfrm>
<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>
</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"""
image_parts = {
    **parts,
    "word/document.xml": document.replace("<w:sectPr>", image_drawing + "<w:sectPr>"),
    "[Content_Types].xml": parts["[Content_Types].xml"].replace(
        "</Types>", '<Default Extension="png" ContentType="image/png"/></Types>'),
    "word/_rels/document.xml.rels": parts["word/_rels/document.xml.rels"].replace(
        "</Relationships>", f'<Relationship Id="marker" Type="{REL}image" Target="media/marker.png"/></Relationships>'),
    "word/media/marker.png": marker_image(),
}
write_fixture("Review with image.docx", image_parts)
