#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  START_SET("NSXMLNode serialization")
  NSXMLElement	*a;
  NSXMLElement	*r;
  NSXMLElement	*c1;
  NSXMLNode	*cdata;
  NSXMLDocument	*d;

  a = [NSXMLElement elementWithName: @"a"];
  [a addAttribute: [NSXMLNode attributeWithName: @"k"
				    stringValue: @"v\"<&>'"]];
  [a addChild: [NSXMLNode textWithStringValue: @"t<&>\"'"]];
  [a addChild: [NSXMLNode commentWithStringValue: @" c "]];
  [a addChild: [NSXMLNode processingInstructionWithName: @"pi"
					    stringValue: @"x y"]];
  cdata = [[[NSXMLNode alloc] initWithKind: NSXMLTextKind
				   options: NSXMLNodeIsCDATA] autorelease];
  [cdata setStringValue: @"<cd>"];
  [a addChild: cdata];
  [a addChild: [NSXMLElement elementWithName: @"empty"]];
  PASS_EQUAL([a XMLString],
    @"<a k=\"v&quot;&lt;&amp;&gt;'\">t&lt;&amp;&gt;\"'<!-- c --><?pi x y?>"
    @"<![CDATA[<cd>]]><empty></empty></a>",
    "text, attributes, comments, processing instructions and CDATA are written");
  PASS_EQUAL([a XMLStringWithOptions: NSXMLNodeCompactEmptyElement],
    @"<a k=\"v&quot;&lt;&amp;&gt;'\">t&lt;&amp;&gt;\"'<!-- c --><?pi x y?>"
    @"<![CDATA[<cd>]]><empty/></a>",
    "an empty element is compact when asked");
  PASS_EQUAL([a XMLStringWithOptions: NSXMLNodeUseSingleQuotes],
    @"<a k='v\"&lt;&amp;&gt;&apos;'>t&lt;&amp;&gt;\"'<!-- c --><?pi x y?>"
    @"<![CDATA[<cd>]]><empty></empty></a>",
    "attribute values may be in single quotes");

  PASS_EQUAL([[NSXMLNode attributeWithName: @"k" stringValue: @"v"] XMLString],
    @"k=\"v\"", "an attribute on its own is written as name and value");
  PASS_EQUAL([[NSXMLNode namespaceWithName: @"p" stringValue: @"urn:p"]
    XMLString], @"xmlns:p=\"urn:p\"", "a namespace is written as a declaration");
  PASS_EQUAL([[NSXMLNode namespaceWithName: @"" stringValue: @"u"] XMLString],
    @"xmlns=\"u\"", "a default namespace is written as xmlns");
  PASS_EQUAL([[NSXMLNode processingInstructionWithName: @"p" stringValue: @""]
    XMLString], @"<?p?>", "an empty processing instruction has no value");

  PASS_EQUAL([[NSXMLElement elementWithName: @"foo" URI: @"urn:x"] XMLString],
    @"<foo></foo>", "a namespace URI alone declares nothing");
  PASS_EQUAL([[NSXMLElement elementWithName: @"q:foo"] XMLString],
    @"<q:foo></q:foo>", "an element is written with its prefix");

  r = [NSXMLElement elementWithName: @"r"];
  c1 = [NSXMLElement elementWithName: @"c1"];
  [c1 addChild: [NSXMLElement elementWithName: @"d" stringValue: @"x"]];
  [r addChild: c1];
  [r addChild: [NSXMLElement elementWithName: @"c2" stringValue: @"y"]];
  PASS_EQUAL([r XMLStringWithOptions: NSXMLNodePrettyPrint],
    @"<r>\n<c1>\n    <d>x</d>\n</c1>\n<c2>y</c2>\n</r>",
    "pretty printing indents by the level in the tree");
  d = [NSXMLDocument documentWithRootElement: r];
  PASS_EQUAL([d XMLString], @"<r><c1><d>x</d></c1><c2>y</c2></r>",
    "a document without a version writes no declaration");
  PASS_EQUAL([d XMLStringWithOptions: NSXMLNodePrettyPrint],
    @"\n<r>\n    <c1>\n        <d>x</d>\n    </c1>\n    <c2>y</c2>\n</r>",
    "a pretty printed document puts its children on lines of their own");
  [d setCharacterEncoding: @"UTF-8"];
  PASS_EQUAL([d XMLString],
    @"<?xml version=\"1.0\" encoding=\"UTF-8\"?><r><c1><d>x</d></c1><c2>y</c2></r>",
    "a document with an encoding writes a declaration");
  [d setStandalone: YES];
  PASS_EQUAL([d XMLString],
    @"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
    @"<r><c1><d>x</d></c1><c2>y</c2></r>",
    "a standalone document says so");

  END_SET("NSXMLNode serialization")
  return 0;
}
