#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSXMLDocument.h>
#import <Foundation/NSXMLElement.h>
#import "GNUstepBase/GSConfig.h"

static NSXMLElement *
element(NSString *name)
{
  return [NSXMLElement elementWithName: name];
}

int main()
{
  START_SET("NSXMLElement namespaces taken and kept")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSXMLElement	*p;
  NSXMLElement	*c;
  NSXMLElement	*g;
  NSXMLDocument	*d;

  p = [NSXMLElement elementWithName: @"b" URI: @"urn:b"];
  c = element(@"c");
  [p addChild: c];
  PASS_EQUAL([c URI], @"urn:b", "an element put in takes its parent's URI");
  g = element(@"g");
  [c addChild: g];
  PASS_EQUAL([g URI], @"urn:b", "and passes it on");
  PASS_EQUAL([element(@"p:x") URI], nil, "a detached element has none");
  [p setURI: @"urn:changed"];
  PASS_EQUAL([c URI], @"urn:b", "a URI taken stays when the parent's changes");
  [c detach];
  PASS_EQUAL([c URI], @"urn:b", "and when the element is taken out");

  p = element(@"p");
  [p addNamespace: [NSXMLNode namespaceWithName: @"" stringValue: @"urn:d"]];
  c = element(@"c");
  [p addChild: c];
  [[p namespaceForPrefix: @""] setStringValue: @"urn:changed"];
  PASS_EQUAL([c URI], @"urn:d", "an element put in takes the namespace in scope");

  p = element(@"p");
  c = element(@"c");
  [p addChild: c];
  [p addNamespace: [NSXMLNode namespaceWithName: @"" stringValue: @"urn:late"]];
  PASS_EQUAL([c URI], @"urn:late", "one declared later is in scope");
  [c detach];
  PASS_EQUAL([c URI], @"urn:late", "and kept when the element is taken out");

  p = element(@"p");
  c = element(@"c");
  [p addChild: c];
  [p setURI: @"urn:a"];
  PASS([c URI] == nil, "a parent's URI set later is not taken");

  p = [NSXMLElement elementWithName: @"n" URI: @"urn:n"];
  [p addNamespace: [NSXMLNode namespaceWithName: @"" stringValue: @"urn:decl"]];
  c = element(@"m");
  [p addChild: c];
  PASS_EQUAL([c URI], @"urn:n", "the parent's URI before its declarations");
  PASS_EQUAL([[NSXMLElement elementWithName: @"x" URI: @""] XMLString],
    @"<x></x>", "a URI alone declares nothing");

  d = [[[NSXMLDocument alloc] initWithXMLString:
    @"<a xmlns='urn:a'><b/></a>" options: 0 error: NULL] autorelease];
  c = (NSXMLElement*)[[d rootElement] childAtIndex: 0];
  [c detach];
  PASS_EQUAL([c URI], @"urn:a", "a parsed element taken out keeps its namespace");
  PASS([[[NSXMLDocument alloc] initWithXMLString: @"<p:c></p:c>"
					  options: 0
					    error: NULL] autorelease] == nil,
    "an undeclared prefix is an error");
#endif
  END_SET("NSXMLElement namespaces taken and kept")
  return 0;
}
