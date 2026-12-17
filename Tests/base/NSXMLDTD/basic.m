#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLDTD")
  NSXMLDocument	*d;
  NSXMLDTD	*dtd;
  NSXMLDTDNode	*lt;

  lt = [NSXMLDTD predefinedEntityDeclarationForName: @"lt"];
  PASS_EQUAL([lt stringValue], @"<", "lt is predefined");
  PASS_EQUAL([lt XMLString], @"<!ENTITY lt \"<\">", "and written as declared");
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  {
    NSXMLDTDNode	*en;
    NSXMLDTDNode	*at;
    NSXMLDTDNode	*el;
    NSXMLDTDNode	*no;

    en = [NSXMLNode DTDNodeWithXMLString: @"<!ENTITY ee SYSTEM \"f.xml\">"];
    PASS([en kind] == NSXMLEntityDeclarationKind, "an entity declaration");
    PASS([en DTDKind] == NSXMLEntityParsedKind, "of a parsed entity");
    PASS_EQUAL([en name], @"ee", "has its name");
    PASS_EQUAL([en systemID], @"f.xml", "and its system ID");
    PASS_EQUAL([en XMLString], @"<!ENTITY ee SYSTEM \"f.xml\">",
      "and is written back");
    at = [NSXMLNode DTDNodeWithXMLString: @"<!ATTLIST root a CDATA #IMPLIED>"];
    PASS([at kind] == NSXMLAttributeDeclarationKind, "an attribute declaration");
    PASS([at DTDKind] == NSXMLAttributeCDATAKind, "of a CDATA attribute");
    PASS_EQUAL([at name], @"a", "has its name");
    PASS_EQUAL([at XMLString], @"<!ATTLIST root a CDATA #IMPLIED>",
      "and is written back");
    el = [NSXMLNode DTDNodeWithXMLString: @"<!ELEMENT root (a|b)*>"];
    PASS([el kind] == NSXMLElementDeclarationKind, "an element declaration");
    PASS([el DTDKind] == NSXMLElementDeclarationElementKind,
      "of element content");
    PASS_EQUAL([el stringValue], @"(a | b)*", "has its content model");
    PASS_EQUAL([el XMLString], @"<!ELEMENT root (a | b)*>",
      "and is written back");
    no = [NSXMLNode DTDNodeWithXMLString:
      @"<!NOTATION gif SYSTEM \"image/gif\">"];
    PASS([no kind] == NSXMLNotationDeclarationKind, "a notation declaration");
    PASS_EQUAL([no systemID], @"image/gif", "has its system ID");
    PASS_EQUAL([no XMLString], @"<!NOTATION gif SYSTEM \"image/gif\">",
      "and is written back");
  }

  d = [NSXMLDocument documentWithRootElement:
    [NSXMLElement elementWithName: @"root"]];
  dtd = [[[NSXMLDTD alloc] init] autorelease];
  [dtd setName: @"root"];
  [dtd addChild: [NSXMLNode DTDNodeWithXMLString: @"<!ELEMENT root ANY>"]];
  [d setDTD: dtd];
  PASS([d childCount] == 1 && [dtd parent] == nil,
    "a DTD set is not a child of the document");
  PASS_EQUAL([d XMLString],
    @"<!DOCTYPE root [\n    <!ELEMENT root ANY>\n]>\n<root></root>",
    "a document writes its DTD");
  PASS([[dtd elementDeclarationForName: @"root"] kind]
    == NSXMLElementDeclarationKind, "a declaration is found by name");
  [dtd setPublicID: @"-//x"];
  [dtd setSystemID: @"x.dtd"];
  PASS_EQUAL([d XMLString],
    @"<!DOCTYPE root PUBLIC \"-//x\" \"x.dtd\" [\n    <!ELEMENT root ANY>\n]>\n"
    @"<root></root>", "with its public and system IDs");
#endif
  END_SET("NSXMLDTD")
  return 0;
}
