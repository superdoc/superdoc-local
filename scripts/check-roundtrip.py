"""Verify exported review markup separately from SuperDoc's renderer."""
import sys
from xml.etree import ElementTree as ET
from zipfile import ZipFile

w = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
with ZipFile(sys.argv[1]) as doc:
    assert doc.testzip() is None
    body = ET.fromstring(doc.read("word/document.xml"))
    visible = "".join(t.text or "" for t in body.iter(w + "t"))
    deleted = "".join(t.text or "" for t in body.iter(w + "delText"))
    assert "The first volunteer walk starts at 9:00 a.m." in visible, "Accepted time missing"
    assert "8:00 a.m." not in visible + deleted, "Accepted deletion survived"
    assert "The check-in table closes at noon." in visible, "Rejected change lost original text"
    assert "1:00 pm" not in visible + deleted, "Rejected insertion survived"
    assert "two" in deleted and "five" in visible, "Pending map-count change lost"
    comments = ET.fromstring(doc.read("word/comments.xml"))
    replies = [c for c in comments if "Confirmed at the north gate." in "".join(t.text or "" for t in c.iter(w + "t"))]
    assert [c.get(w + "author") for c in replies] == ["Synthetic reviewer"], "Reply missing or saved without the reviewer name"
    assert any(p.tag == w + "tbl" for p in body.iter()), "Table lost"
    assert any("FIELDWORK COLLECTIVE" in doc.read(name).decode() for name in doc.namelist() if name.startswith("word/header"))
    assert sum(1 for _ in body.iter(w + "ins")) > 0, "No pending insertion survived"
    assert sum(1 for _ in body.iter(w + "del")) > 0, "No pending deletion survived"
    if len(sys.argv) > 2:
        with ZipFile(sys.argv[2]) as fixture:
            original = fixture.read("word/media/marker.png")
            source_body = ET.fromstring(fixture.read("word/document.xml"))
            source_text = "".join(t.text or "" for t in source_body.iter(w + "t"))
            if "Combined meeting area" in source_text:
                assert any(e.get(w + "val") == "2" for e in body.iter(w + "gridSpan")), "Merged cell lost"
                assert "East sector" in visible and "West sector" in visible, "Unmerged table cells lost"
                assert "Combined meeting area" in "".join(t.text or "" for t in body.iter(w + "t"))
            if "Inspect the north gate" in source_text:
                assert len(list(body.iter(w + "numPr"))) >= 4, "List numbering lost"
                assert "Inspect the north gate" in "".join(t.text or "" for t in body.iter(w + "t"))
            if "Route section 3" in source_text:
                assert sum(e.get(w + "type") == "page" for e in body.iter(w + "br")) >= 3, "Explicit page breaks lost"
                assert "Route section 3" in "".join(t.text or "" for t in body.iter(w + "t"))
            if "word/footer1.xml" in fixture.namelist():
                assert any("FIELDWORK RECORD" in doc.read(n).decode() for n in doc.namelist() if n.startswith("word/footer")), "Footer lost"
        saved = [doc.read(name) for name in doc.namelist() if name.startswith("word/media/") and not name.endswith("/")]
        assert original in saved, "Embedded image bytes changed or disappeared"
        assert any(element.tag == w + "drawing" for element in body.iter()), "Image anchor lost"
        print("PASS: original embedded PNG and drawing anchor preserved")
print("PASS: OOXML archive, comment reply, table, header and review markup")
