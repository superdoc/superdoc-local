"""Independent story-qualified decision check on the generated stress fixture."""
import sys
from zipfile import ZipFile
from xml.etree import ElementTree as E
w = '{http://schemas.openxmlformats.org/wordprocessingml/2006/main}'
with ZipFile(sys.argv[1]) as after, ZipFile(sys.argv[2]) as before:
    for part in ['word/document.xml', 'word/footer1.xml']:
        original = E.fromstring(before.read(part)); saved = E.fromstring(after.read(part))
        for mark in ['ins', 'del']:
            assert len(list(original.iter(w+mark))) == len(list(saved.iter(w+mark))), part+' lost a pending change'
    header = E.fromstring(after.read('word/header1.xml'))
    assert not list(header.iter(w+'ins')), 'Accepted header revision still pending'
    assert 'Synthetic header revision' in ''.join(t.text or '' for t in header.iter(w+'t'))
    assert len(list(E.fromstring(after.read('word/comments.xml')))) == len(list(E.fromstring(before.read('word/comments.xml'))))
print('PASS: header accepted; body, footer with reused Word revision id, and comment directory preserved')
