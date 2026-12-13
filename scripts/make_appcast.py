"""Writes a one-item Sparkle appcast for the release being published."""
import argparse
import re
from email.utils import formatdate
from xml.sax.saxutils import escape, quoteattr

parser = argparse.ArgumentParser()
parser.add_argument("--version", required=True)
parser.add_argument("--build", required=True)
parser.add_argument("--url", required=True)
parser.add_argument("--notes", required=True)
parser.add_argument("--signature-attrs", required=True,
                    help='output of sign_update: sparkle:edSignature="..." length="..."')
parser.add_argument("--min-system", default="14.0")
args = parser.parse_args()

sig = re.search(r'sparkle:edSignature="([^"]+)"', args.signature_attrs)
length = re.search(r'length="(\d+)"', args.signature_attrs)
if not sig or not length:
    raise SystemExit("could not read sign_update output")

print(f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Cursomo</title>
    <item>
      <title>Version {escape(args.version)}</title>
      <pubDate>{formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{escape(args.build)}</sparkle:version>
      <sparkle:shortVersionString>{escape(args.version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{escape(args.min_system)}</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>{escape(args.notes)}</sparkle:fullReleaseNotesLink>
      <enclosure url={quoteattr(args.url)}
                 type="application/octet-stream"
                 sparkle:edSignature={quoteattr(sig.group(1))}
                 length="{length.group(1)}" />
    </item>
  </channel>
</rss>""")
