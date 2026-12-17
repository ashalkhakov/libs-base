#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSXMLDocument.h>
#import <Foundation/NSXMLElement.h>
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLNode names, prefixes and URIs")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSXMLNode	*n;
  NSXMLElement	*e;

  PASS([[[[NSXMLNode alloc] initWithKind: NSXMLElementKind] autorelease]
    prefix] != nil, "an element without a name has a prefix");
  PASS_EQUAL([[NSXMLElement elementWithName: @"p:c"] prefix], @"p",
    "an element's prefix comes from its name");
  PASS_EQUAL([[NSXMLElement elementWithName: @"c"] prefix], @"",
    "an unprefixed element's prefix is empty");
  PASS_EQUAL([[NSXMLNode namespaceWithName: @"p" stringValue: @"urn:p"] prefix],
    @"", "a namespace's prefix is empty");
  PASS_EQUAL([[NSXMLNode processingInstructionWithName: @"p:c" stringValue: @"v"]
    localName], @"p:c", "a processing instruction's local name is its name");
  PASS_EQUAL([[NSXMLNode processingInstructionWithName: @"p:c" stringValue: @"v"]
    prefix], @"", "and its prefix is empty");
  PASS([[NSXMLNode commentWithStringValue: @"x"] prefix] == nil,
    "a comment has no prefix");
  PASS([[NSXMLNode textWithStringValue: @"x"] prefix] == nil,
    "nor has text");
  PASS([[NSXMLDocument documentWithRootElement:
    [NSXMLElement elementWithName: @"a"]] prefix] == nil,
    "nor has a document");

  n = [NSXMLNode textWithStringValue: @"x"];
  [n setName: @"p:c"];
  PASS([n name] == nil, "text takes no name");

  PASS_EQUAL([[NSXMLElement elementWithName: @"a" URI: @""] URI], @"",
    "an element's empty URI is kept");
  PASS_EQUAL([[NSXMLNode attributeWithName: @"k" URI: @"" stringValue: @"v"] URI],
    @"", "and an attribute's");
  e = [NSXMLElement elementWithName: @"a" URI: @"urn:a"];
  [e setURI: nil];
  PASS([e URI] == nil, "a URI set to nil is nil");
#endif
  END_SET("NSXMLNode names, prefixes and URIs")
  return 0;
}
