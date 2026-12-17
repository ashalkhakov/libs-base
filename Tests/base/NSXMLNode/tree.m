#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  START_SET("NSXMLNode tree")
  NSXMLElement	*e = [NSXMLElement elementWithName: @"e"];
  NSXMLElement	*e2 = [NSXMLElement elementWithName: @"e2"];
  NSXMLElement	*top;
  NSXMLElement	*child;
  NSXMLElement	*copy;
  NSXMLNode	*a = [NSXMLNode attributeWithName: @"k" stringValue: @"v"];
  NSXMLNode	*a2 = [NSXMLNode attributeWithName: @"k" stringValue: @"v2"];
  NSXMLDocument	*d;

  [e addAttribute: a];
  PASS([a parent] == e, "an attribute's parent is its element");
  PASS([a index] == 0, "an attribute has an index among the attributes");
  PASS([a level] == 1, "an attribute is a level below its element");
  PASS([a nextSibling] == nil, "an attribute has no siblings");
  [e addAttribute: a2];
  PASS([[e attributes] count] == 1 && [e attributeForName: @"k"] == a2,
    "an attribute with another value replaces one of the same name");
  PASS([a parent] == nil, "the replaced attribute is detached");
  PASS_RUNS([e2 addAttribute: a], "so it may be added elsewhere");

  PASS([[NSXMLElement elementWithName: @"a"] children] == nil,
    "an element without children has nil children");
  PASS([[NSXMLElement elementWithName: @"a"] attributes] == nil,
    "and nil attributes");
  PASS([[NSXMLNode textWithStringValue: @"x"] childCount] == 0,
    "a text node has no children");

  top = [NSXMLElement elementWithName: @"top"];
  child = [NSXMLElement elementWithName: @"child"];
  [top addChild: child];
  PASS_EXCEPTION([e addChild: child], NSInternalInconsistencyException,
    "a node may not have two parents");
  [child detach];
  PASS([child parent] == nil && [top childCount] == 0,
    "a detached node leaves its parent");

  [top addChild: child];
  [child addAttribute: [NSXMLNode attributeWithName: @"z" stringValue: @"1"]];
  copy = [[top copy] autorelease];
  PASS([copy parent] == nil, "a copy has no parent");
  PASS_EQUAL([copy XMLString], [top XMLString], "a copy writes the same XML");
  PASS([copy childAtIndex: 0] != child, "a copy's children are copies");
  PASS([copy isEqual: top], "a copy is equal to the original");
  [[copy childAtIndex: 0] setName: @"other"];
  PASS_EQUAL([child name], @"child", "changing a copy leaves the original");
  PASS(NO == [copy isEqual: top], "and makes it differ");

  d = [NSXMLDocument document];
  [d addChild: [NSXMLNode commentWithStringValue: @"c"]];
  [d addChild: [NSXMLElement elementWithName: @"r"]];
  PASS([[d rootElement] index] == 1, "the root element need not come first");
  PASS_EXCEPTION([d addChild: [NSXMLElement elementWithName: @"second"]],
    NSInternalInconsistencyException, "a document has one root element");
  PASS([d childCount] == 2, "and a failed addition adds nothing");
  PASS([[d rootElement] rootDocument] == d, "a node knows its document");
  PASS([top rootDocument] == nil, "a node out of a document has none");
  END_SET("NSXMLNode tree")
  return 0;
}
