#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  START_SET("NSXMLElement namespaces in scope")
  NSXMLElement	*n1;
  NSXMLElement	*n2;
  NSXMLElement	*n3;
  NSXMLElement	*h;
  NSXMLElement	*x;
  NSXMLElement	*u;
  NSXMLElement	*ns2;
  NSXMLElement	*ch;
  NSXMLNode	*ns;

  n1 = [NSXMLElement elementWithName: @"n1"];
  [n1 addNamespace: [NSXMLNode namespaceWithName: @"" stringValue: @"urn:def"]];
  n2 = [NSXMLElement elementWithName: @"n2"];
  [n1 addChild: n2];
  PASS_EQUAL([n2 URI], @"urn:def", "a child is in the default namespace in scope");
  PASS_EQUAL([n1 URI], @"urn:def", "so is the element declaring it");
  PASS_EQUAL([n1 XMLString], @"<n1 xmlns=\"urn:def\"><n2></n2></n1>",
    "only the declaring element writes the declaration");
  n3 = [NSXMLElement elementWithName: @"z:n3"];
  [n1 addChild: n3];
  PASS([n3 URI] == nil, "a prefix declared nowhere has no URI");
  [n1 addNamespace: [NSXMLNode namespaceWithName: @"z" stringValue: @"urn:z"]];
  PASS_EQUAL([n3 URI], @"urn:z", "the prefix is resolved once it is declared");

  h = [NSXMLElement elementWithName: @"h"];
  x = [NSXMLElement elementWithName: @"p:x"];
  [h addChild: x];
  [h addNamespace: [NSXMLNode namespaceWithName: @"p" stringValue: @"urn:p"]];
  [x setURI: @"urn:other"];
  PASS_EQUAL([x URI], @"urn:other", "a URI set wins over the one in scope");
  PASS_EQUAL([x name], @"p:x", "setting the URI leaves the name");
  [x setURI: nil];
  PASS([x URI] == nil, "a URI set to nil stays nil");

  u = [NSXMLElement elementWithName: @"u" URI: @"urn:u"];
  [u setName: @"q:u"];
  PASS_EQUAL([u URI], @"urn:u", "renaming keeps the URI");

  ns = [NSXMLNode namespaceWithName: @"p" stringValue: @"urn:p"];
  [n2 addNamespace: ns];
  PASS([ns parent] == n2, "a namespace's parent is the element declaring it");
  PASS([[n2 namespaces] objectAtIndex: 0] == ns, "the element keeps the node");
  PASS_EXCEPTION([u addNamespace: ns], NSInternalInconsistencyException,
    "a namespace may not be declared by two elements");

  ns2 = [NSXMLElement elementWithName: @"n"];
  [ns2 addNamespace: [NSXMLNode namespaceWithName: @"q" stringValue: @"urn:1"]];
  [ns2 addNamespace: [NSXMLNode namespaceWithName: @"q" stringValue: @"urn:2"]];
  PASS([[ns2 namespaces] count] == 1, "a namespace replaces one with its prefix");
  PASS_EQUAL([[ns2 namespaceForPrefix: @"q"] stringValue], @"urn:2",
    "the later one is kept");
  PASS([ns2 namespaceForPrefix: @"xml"] == nil,
    "namespaceForPrefix: looks at the element's own declarations");
  PASS_EQUAL([ns2 resolvePrefixForNamespaceURI: @"urn:2"], @"q",
    "a prefix is found for a URI");
  ch = [NSXMLElement elementWithName: @"ch"];
  [ns2 addChild: ch];
  PASS([ch namespaceForPrefix: @"q"] == nil,
    "a child declares nothing itself");
  PASS_EQUAL([[ch resolveNamespaceForName: @"q:x"] stringValue], @"urn:2",
    "a child resolves a prefix declared above it");
  PASS_EQUAL([ch resolvePrefixForNamespaceURI: @"urn:2"], @"q",
    "and the prefix of a URI declared above it");

  PASS_EQUAL([NSXMLNode localNameForName: @"a:b:c"], @"b:c",
    "a local name follows the first colon");
  PASS_EQUAL([NSXMLNode prefixForName: @"a:b:c"], @"a",
    "a prefix comes before the first colon");
  PASS_EQUAL([NSXMLNode prefixForName: @"b"], @"", "an unprefixed name has none");
  PASS_EQUAL([[NSXMLNode predefinedNamespaceForPrefix: @"xml"] stringValue],
    @"http://www.w3.org/XML/1998/namespace", "the xml namespace is predefined");
  PASS_EQUAL([[NSXMLNode predefinedNamespaceForPrefix: @"xs"] stringValue],
    @"http://www.w3.org/2001/XMLSchema", "so is XML Schema's");
  END_SET("NSXMLElement namespaces in scope")
  return 0;
}
