#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLNode XPath")
  NSXMLElement	*top = [NSXMLElement elementWithName: @"top"];
  NSXMLElement	*m = [NSXMLElement elementWithName: @"m"];
  NSXMLElement	*e = [NSXMLElement elementWithName: @"e"];
  NSXMLDocument	*d;
  NSXMLNode	*k = [NSXMLNode attributeWithName: @"k" stringValue: @"v"];

  [m addChild: [NSXMLNode textWithStringValue: @"a"]];
  [m addChild: [NSXMLElement elementWithName: @"b" stringValue: @"x"]];
  [top addChild: m];
  [top addChild: [NSXMLNode commentWithStringValue: @"cm"]];
  [top addChild: e];
  [e addAttribute: k];
  PASS_EQUAL([top XPath], @"top", "an element out of a document");
  PASS_EQUAL([e XPath], @"top/e[1]", "an element below it");
  PASS_EQUAL([k XPath], @"top/e[1]/@k", "an attribute");
  d = [NSXMLDocument documentWithRootElement: top];
  PASS_EQUAL([d XPath], @"", "a document");
  PASS_EQUAL([[m childAtIndex: 0] XPath], @"/top[1]/m[1]/node()[1]",
    "text in a document");
  PASS_EQUAL([[m childAtIndex: 1] XPath], @"/top[1]/m[1]/b[1]",
    "an element in a document");
  PASS_EQUAL([[top childAtIndex: 1] XPath], @"/top[1]/node()[2]",
    "a comment in a document");
  PASS_EQUAL([[NSXMLNode textWithStringValue: @"x"] XPath], @"",
    "a node on its own");
#if GS_USE_LIBXML
  {
    NSXMLElement	*r;
    NSError		*err = nil;
    NSArray		*found;

    found = [d nodesForXPath: @"//b" error: &err];
    PASS([found count] == 1 && [found objectAtIndex: 0] == [m childAtIndex: 1],
      "a query finds the node in the tree");
    found = [e nodesForXPath: @"@k" error: &err];
    PASS([found count] == 1 && [found objectAtIndex: 0] == k,
      "and an attribute");
    found = [d nodesForXPath: @"//nothing" error: &err];
    PASS(found != nil && [found count] == 0 && err == nil,
      "a query without matches finds nothing");
    r = [[[NSXMLElement alloc] initWithXMLString: @"<r><a>1</a><a>2</a></r>"
					    error: NULL] autorelease];
    found = [r nodesForXPath: @"a[2]" error: NULL];
    PASS_EQUAL([[found lastObject] stringValue], @"2",
      "a query runs on an element out of a document");
    found = [r objectsForXQuery: @"count(a)" error: &err];
    PASS_EQUAL([found lastObject], [NSNumber numberWithInt: 2],
      "a query may give a number");
    PASS([r nodesForXPath: @"count(a)" error: NULL] == nil,
      "but a node query gives no number");
    err = nil;
    PASS([r nodesForXPath: @"((" error: &err] == nil && err != nil,
      "a bad query gives an error");
  }
#endif
  END_SET("NSXMLNode XPath")
  return 0;
}
