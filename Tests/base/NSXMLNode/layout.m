#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSXMLDocument.h>
#import <Foundation/NSXMLDTD.h>
#import <Foundation/NSXMLElement.h>
#import "GNUstepBase/GSConfig.h"

static NSXMLElement *
element(NSString *name)
{
  return [NSXMLElement elementWithName: name];
}

int main()
{
  START_SET("NSXMLNode layout")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSUInteger	pp = NSXMLNodePrettyPrint;
  NSXMLElement	*r;
  NSXMLElement	*c1;
  NSXMLElement	*w;
  NSXMLElement	*m;
  NSXMLElement	*e;
  NSXMLElement	*a;
  NSXMLElement	*b;
  NSXMLElement	*c;
  NSXMLDocument	*doc;
  NSXMLDTD	*dtd;
  NSString	*s;

  r = element(@"r");
  c1 = element(@"c1");
  [c1 addChild: [NSXMLElement elementWithName: @"d" stringValue: @"x"]];
  [r addChild: c1];
  [r addChild: [NSXMLElement elementWithName: @"c2" stringValue: @"y"]];
  doc = [NSXMLDocument documentWithRootElement: r];
  PASS_EQUAL([c1 XMLStringWithOptions: pp],
    @"<c1>\n        <d>x</d>\n    </c1>",
    "a node is indented by its level in the whole tree");

  [doc insertChild: [NSXMLNode commentWithStringValue: @"k"] atIndex: 0];
  [doc addChild: [NSXMLNode processingInstructionWithName: @"p"
					      stringValue: @"v"]];
  PASS_EQUAL([doc XMLString], @"<!--k--><r><c1><d>x</d></c1><c2>y</c2></r><?p v?>",
    "a document's top-level nodes follow one another");
  PASS_EQUAL([doc XMLStringWithOptions: pp],
    @"\n<!--k-->\n<r>\n    <c1>\n        <d>x</d>\n    </c1>\n"
    @"    <c2>y</c2>\n</r>\n<?p v?>",
    "pretty printed, each starts a line");
  [doc setVersion: @"1.0"];
  PASS_EQUAL([doc XMLString],
    @"<?xml version=\"1.0\"?><!--k--><r><c1><d>x</d></c1><c2>y</c2></r><?p v?>",
    "the declaration comes first");
  PASS_EQUAL([doc XMLStringWithOptions: pp],
    @"<?xml version=\"1.0\"?>\n<!--k-->\n<r>\n    <c1>\n        <d>x</d>\n"
    @"    </c1>\n    <c2>y</c2>\n</r>\n<?p v?>",
    "and the nodes after it start lines when pretty printed");

  m = element(@"m");
  [m addChild: [NSXMLNode textWithStringValue: @"a"]];
  [m addChild: element(@"b")];
  [m addChild: [NSXMLNode textWithStringValue: @"c"]];
  w = element(@"w");
  [w addChild: m];
  [w addChild: element(@"e")];
  PASS_EQUAL([w XMLStringWithOptions: pp],
    @"<w>\n<m>a<b></b>\n    c</m>\n<e></e>\n</w>",
    "text and the node after text stay on the line");

  e = element(@"cm");
  [e addChild: [NSXMLNode commentWithStringValue: @"z"]];
  [e addChild: element(@"q")];
  PASS_EQUAL([e XMLStringWithOptions: pp], @"<cm>\n<!--z-->\n<q></q>\n</cm>",
    "a comment child starts a line");
  e = element(@"at");
  [e addAttribute: [NSXMLNode attributeWithName: @"k" stringValue: @"v"]];
  [e addChild: element(@"i")];
  PASS_EQUAL([e XMLStringWithOptions: pp], @"<at k=\"v\">\n<i></i>\n</at>",
    "attributes stay in the start tag");

  a = element(@"a");
  b = element(@"b");
  c = element(@"c");
  [c addChild: element(@"dd")];
  [b addChild: c];
  [a addChild: b];
  PASS_EQUAL([a XMLStringWithOptions: pp],
    @"<a>\n<b>\n    <c>\n        <dd></dd>\n    </c>\n</b>\n</a>",
    "a detached element's children are at its own indentation");
  PASS_EQUAL([b XMLStringWithOptions: pp],
    @"<b>\n    <c>\n        <dd></dd>\n    </c>\n</b>",
    "and its descendants deeper");

  doc = [[[NSXMLDocument alloc] initWithXMLString:
    @"<!DOCTYPE a [<!ELEMENT a ANY><!ATTLIST a k CDATA #IMPLIED>"
    @"<!ENTITY e \"v\">]><a><b/></a>" options: 0 error: NULL] autorelease];
  s = @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE a [\n"
    @"    <!ELEMENT a ANY>\n    <!ATTLIST a k CDATA #IMPLIED>\n"
    @"    <!ENTITY e \"v\">\n]>\n";
  PASS_EQUAL([doc XMLString], [s stringByAppendingString: @"<a><b></b></a>"],
    "a parsed document is written with a declaration and its DTD");
  PASS_EQUAL([doc XMLStringWithOptions: pp],
    [s stringByAppendingString: @"\n<a>\n    <b></b>\n</a>"],
    "pretty printed, the root starts a line after the DTD");
  PASS_EQUAL([[doc DTD] XMLString],
    @"    <!ELEMENT a ANY>\n    <!ATTLIST a k CDATA #IMPLIED>\n"
    @"    <!ENTITY e \"v\">\n",
    "a DTD alone is written as its declarations");

  doc = [[[NSXMLDocument alloc] initWithXMLString: @"<a>t</a>"
					   options: 0
					     error: NULL] autorelease];
  PASS_EQUAL([doc XMLString], @"<?xml version=\"1.0\" encoding=\"UTF-8\"?><a>t</a>",
    "a parsed document without a declaration is written with one");
  PASS_EQUAL([doc version], @"1.0", "it has version 1.0");
  PASS_EQUAL([doc characterEncoding], @"UTF-8", "and is in UTF-8");
  [doc setCharacterEncoding: nil];
  PASS_EQUAL([doc XMLString], @"<?xml version=\"1.0\"?><a>t</a>",
    "without an encoding the declaration has none");
  [doc setVersion: nil];
  PASS_EQUAL([doc XMLString], @"<a>t</a>",
    "and without a version there is no declaration");

  dtd = [[[NSXMLDTD alloc] init] autorelease];
  [dtd setName: @"a"];
  [dtd addChild: [NSXMLNode DTDNodeWithXMLString: @"<!ELEMENT a ANY>"]];
  [dtd addChild: [NSXMLNode DTDNodeWithXMLString:
    @"<!NOTATION n SYSTEM \"s\">"]];
  PASS_EQUAL([dtd XMLString],
    @"    <!ELEMENT a ANY>\n    <!NOTATION n SYSTEM \"s\">\n",
    "a named DTD alone is written as its declarations too");
  doc = [NSXMLDocument documentWithRootElement: element(@"a")];
  [doc setDTD: dtd];
  PASS_EQUAL([doc XMLString], @"<!DOCTYPE a [\n    <!ELEMENT a ANY>\n"
    @"    <!NOTATION n SYSTEM \"s\">\n]>\n<a></a>",
    "a notation is written where it is in the DTD");

  e = element(@"x");
  [e addChild: [[[NSXMLNode alloc] initWithKind: NSXMLTextKind
					 options: NSXMLNodeIsCDATA] autorelease]];
  [[e childAtIndex: 0] setStringValue: @"c"];
  [e addChild: element(@"y")];
  r = element(@"top");
  [r addChild: e];
  PASS_EQUAL([r XMLStringWithOptions: pp],
    @"<top>\n<x><![CDATA[c]]><y></y>\n</x>\n</top>",
    "CDATA is laid out as text");
#endif
  END_SET("NSXMLNode layout")
  return 0;
}
