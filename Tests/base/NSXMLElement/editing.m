#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSXMLDocument.h>
#import <Foundation/NSXMLElement.h>
#import "GNUstepBase/GSConfig.h"

static NSXMLNode *
text(NSString *s)
{
  return [NSXMLNode textWithStringValue: s];
}

static NSXMLNode *
cdata(NSString *s)
{
  NSXMLNode	*n;

  n = [[[NSXMLNode alloc] initWithKind: NSXMLTextKind
			       options: NSXMLNodeIsCDATA] autorelease];
  [n setStringValue: s];
  return n;
}

int main()
{
  START_SET("NSXMLElement editing")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSXMLElement	*e;
  NSXMLElement	*x;
  NSXMLNode	*a;
  NSXMLNode	*b;
  NSXMLNode	*k;
  NSXMLDocument	*d;

  e = [NSXMLElement elementWithName: @"e"];
  PASS_EXCEPTION([e addChild: [NSXMLNode namespaceWithName: @"p"
					       stringValue: @"u"]],
    NSInternalInconsistencyException, "an element refuses a namespace child");
  PASS_EXCEPTION([e addChild: [NSXMLNode attributeWithName: @"k"
					       stringValue: @"v"]],
    NSInternalInconsistencyException, "and an attribute child");
  PASS_EXCEPTION([e addAttribute: (NSXMLNode*)[NSXMLElement elementWithName: @"b"]],
    NSInternalInconsistencyException, "addAttribute: takes only attributes");
  PASS_EXCEPTION([e addNamespace: [NSXMLNode attributeWithName: @"k"
						   stringValue: @"v"]],
    NSInternalInconsistencyException, "addNamespace: takes only namespaces");
  PASS_RUNS([e addChild: nil], "adding nil does nothing");
  a = text(@"t");
  [e addChild: a];
  PASS_RUNS([e replaceChildAtIndex: 0 withNode: a],
    "a child may replace itself");

  [e addAttribute: [NSXMLNode attributeWithName: @"a" stringValue: @"1"]];
  [e addAttribute: [NSXMLNode attributeWithName: @"b" stringValue: @"2"]];
  k = [NSXMLNode attributeWithName: @"a" stringValue: @"3"];
  [e addAttribute: k];
  PASS_EQUAL([e XMLString], @"<e a=\"3\" b=\"2\">t</e>",
    "an attribute replaced keeps its place");
  [e addNamespace: [NSXMLNode namespaceWithName: @"p" stringValue: @"urn:1"]];
  [e addNamespace: [NSXMLNode namespaceWithName: @"q" stringValue: @"urn:2"]];
  [e addNamespace: [NSXMLNode namespaceWithName: @"p" stringValue: @"urn:3"]];
  PASS_EQUAL([e XMLString],
    @"<e xmlns:p=\"urn:3\" xmlns:q=\"urn:2\" a=\"3\" b=\"2\">t</e>",
    "and so does a namespace");

  e = [NSXMLElement elementWithName: @"e"];
  [e addAttribute: [NSXMLNode attributeWithName: @"k" stringValue: @"é"]];
  PASS_EQUAL([[e attributeForName: @"k"] XMLString], @"k=\"é\"",
    "an attribute is written as it is");

  e = [NSXMLElement elementWithName: @"e"];
  a = text(@"a");
  [e addChild: a];
  [e normalizeAdjacentTextNodesPreservingCDATA: YES];
  PASS([e childAtIndex: 0] == a, "a lone text child is left as it is");
  a = text(@"b");
  [e addChild: a];
  [e normalizeAdjacentTextNodesPreservingCDATA: YES];
  PASS([e childCount] == 1 && [a parent] == nil
    && [[[e childAtIndex: 0] stringValue] isEqualToString: @"ab"],
    "adjacent text becomes one new node");
  e = [NSXMLElement elementWithName: @"e"];
  [e addChild: text(@"")];
  [e addChild: [NSXMLElement elementWithName: @"x"]];
  [e normalizeAdjacentTextNodesPreservingCDATA: YES];
  PASS_EQUAL([e XMLString], @"<e><x></x></e>", "empty text goes");
  e = [NSXMLElement elementWithName: @"e"];
  b = text(@"a");
  [e addChild: b];
  [e addChild: cdata(@"b")];
  [e normalizeAdjacentTextNodesPreservingCDATA: YES];
  PASS_EQUAL([e XMLString], @"<e>a<![CDATA[b]]></e>", "CDATA may be kept");
  PASS([b parent] == nil, "text is replaced even alone among other nodes");
  [e normalizeAdjacentTextNodesPreservingCDATA: NO];
  PASS_EQUAL([e XMLString], @"<e>ab</e>", "or joined");

  e = [NSXMLElement elementWithName: @"e"];
  x = [NSXMLElement elementWithName: @"x"];
  [x addChild: text(@"")];
  [x addChild: cdata(@"c")];
  [e addChild: x];
  [e normalizeAdjacentTextNodesPreservingCDATA: YES];
  PASS([x childCount] == 2, "a lone child is not normalized");
  d = [[[NSXMLDocument alloc] initWithXMLString: @"<b><a/><![CDATA[]]></b>"
					 options: 0
					   error: NULL] autorelease];
  PASS([[d rootElement] childCount] == 1, "an empty CDATA section is not read");

  e = [NSXMLElement elementWithName: @"r" stringValue: @"T"];
  [e addChild: [NSXMLNode commentWithStringValue: @"rc"]];
  PASS_EQUAL([e stringValue], @"Trc", "an element's string value has comments");
  d = [[[NSXMLDocument alloc] initWithRootElement: nil] autorelease];
  [d addChild: [NSXMLNode commentWithStringValue: @"C"]];
  [d addChild: [NSXMLNode processingInstructionWithName: @"p" stringValue: @"P"]];
  [d addChild: e];
  PASS_EQUAL([d stringValue], @"CPTrc",
    "a document's has comments and processing instructions");

  x = [NSXMLElement elementWithName: @"new"];
  [d setRootElement: x];
  PASS_EQUAL([d XMLString], @"<!--C--><?p P?><new></new>",
    "setting the root replaces only the root element");
  PASS_RUNS([d setRootElement: x], "the root may be set again");
  [x setStringValue: @"é"];
  PASS_EQUAL([d XMLString], @"<!--C--><?p P?><new>é</new>",
    "a document without an encoding is written in UTF-8");
#endif
  END_SET("NSXMLElement editing")
  return 0;
}
