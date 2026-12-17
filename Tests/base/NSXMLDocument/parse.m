#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLDocument parsing")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSError	*err = nil;
  NSXMLDocument	*x;
  NSXMLDocument	*w;
  NSXMLElement	*r;
  NSXMLElement	*b;
  NSXMLElement	*pc;

  x = [[[NSXMLDocument alloc] initWithXMLString:
    @"<?xml version=\"1.0\"?><!DOCTYPE a [<!ELEMENT a ANY><!ENTITY e \"ent\">]>"
    @"<a xmlns=\"urn:d\" xmlns:p=\"urn:p\" p:k=\"1\" k=\"2\"><b>&e;</b><p:c/>"
    @"<!--x--></a>" options: 0 error: &err] autorelease];
  PASS(x != nil && err == nil, "a document with a DTD is parsed");
  PASS([x childCount] == 1, "the DTD is not one of the document's children");
  PASS([x DTD] != nil && [[x DTD] parent] == nil,
    "the DTD belongs to the document without being its child");
  PASS_EQUAL([[x DTD] name], @"a", "the DTD has its name");
  PASS_EQUAL([x version], @"1.0", "a parsed document has its version");
  PASS_EQUAL([x characterEncoding], @"UTF-8", "and an encoding");
  r = [x rootElement];
  PASS([[r namespaces] count] == 2, "the root element declares two namespaces");
  PASS([[r attributes] count] == 2, "and has two attributes");
  PASS_EQUAL([[r attributeForName: @"p:k"] URI], @"urn:p",
    "a prefixed attribute is in its namespace");
  PASS([[r attributeForName: @"k"] URI] == nil,
    "an unprefixed attribute is in none");
  PASS([r childCount] == 3, "the root element has its children");
  b = (NSXMLElement*)[r childAtIndex: 0];
  PASS_EQUAL([b URI], @"urn:d", "an element is in the default namespace");
  PASS_EQUAL([b stringValue], @"ent", "an entity is replaced by its text");
  pc = [[r elementsForLocalName: @"c" URI: @"urn:p"] lastObject];
  PASS_EQUAL([pc name], @"p:c", "a prefixed element keeps its prefix");
  PASS_EQUAL([pc prefix], @"p", "and has it as its prefix");
  PASS([[x XMLString] hasSuffix: @"?>\n<!DOCTYPE a [\n"
    @"    <!ELEMENT a ANY>\n    <!ENTITY e \"ent\">\n]>\n"
    @"<a xmlns=\"urn:d\" xmlns:p=\"urn:p\" p:k=\"1\" k=\"2\"><b>ent</b>"
    @"<p:c></p:c><!--x--></a>"], "the document is written back");
  [r detach];
  PASS_EQUAL([r URI], @"urn:d", "a detached element keeps its namespace");

  w = [[[NSXMLDocument alloc] initWithXMLString: @"<a> <b/> <c/> </a>"
					options: 0
					  error: NULL] autorelease];
  PASS([[w rootElement] childCount] == 2,
    "whitespace between elements is dropped");
  w = [[[NSXMLDocument alloc] initWithXMLString: @"<a> <b/> x </a>"
					options: NSXMLNodePreserveWhitespace
					  error: NULL] autorelease];
  PASS_EQUAL([[w rootElement] XMLString], @"<a> <b></b> x </a>",
    "whitespace may be kept");

  w = [[[NSXMLDocument alloc] initWithXMLString: @"<a>x&lt;&amp;<![CDATA[c]]>y</a>"
					options: 0
					  error: NULL] autorelease];
  PASS([[w rootElement] childCount] == 1, "CDATA joins the text around it");
  PASS_EQUAL([[w rootElement] stringValue], @"x<&cy", "with references resolved");
  w = [[[NSXMLDocument alloc] initWithXMLString: @"<a>x<![CDATA[c]]>y</a>"
					options: NSXMLNodePreserveCDATA
					  error: NULL] autorelease];
  PASS([[w rootElement] childCount] == 3, "CDATA may be kept");
  PASS_EQUAL([[[w rootElement] childAtIndex: 1] XMLString], @"<![CDATA[c]]>",
    "and is written as CDATA");

  w = [[[NSXMLDocument alloc] initWithXMLString:
    @"<?xml version=\"1.1\" encoding=\"ISO-8859-1\"?><a>\xC3\xA9</a>"
					options: 0
					  error: NULL] autorelease];
  PASS_EQUAL([w version], @"1.1", "a declared version is kept");
  PASS_EQUAL([w characterEncoding], @"ISO-8859-1", "so is a declared encoding");

  err = nil;
  w = [[NSXMLDocument alloc] initWithXMLString: @"<a>" options: 0 error: &err];
  PASS(w == nil, "a document that is not well formed is not made");
  PASS_EQUAL([err domain], NSXMLParserErrorDomain, "the error is the parser's");
  err = nil;
  w = [[NSXMLDocument alloc] initWithXMLString: @"" options: 0 error: &err];
  PASS(w == nil && [err code] == 4, "empty data is an error");

  r = [[[NSXMLElement alloc] initWithXMLString: @"<r><a>1</a></r>" error: NULL]
    autorelease];
  PASS(r != nil && [r parent] == nil && [r rootDocument] == nil,
    "an element made from a string has no document");
#endif
  END_SET("NSXMLDocument parsing")
  return 0;
}
