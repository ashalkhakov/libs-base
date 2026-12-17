#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLDocument services")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSError	*err = nil;
  NSXMLDocument	*d;
  NSXMLDocument	*v;
  NSData	*data;
  NSString	*s;

  d = [[[NSXMLDocument alloc] initWithXMLString:
    @"<a xmlns=\"urn:d\" xmlns:p=\"urn:p\" p:k=\"1\" k=\"2\"><b>t</b><p:c/><!--x--></a>"
    options: 0 error: &err] autorelease];
  PASS_EQUAL([d canonicalXMLStringPreservingComments: YES],
    @"<a xmlns=\"urn:d\" xmlns:p=\"urn:p\" k=\"2\" p:k=\"1\"><b>t</b>"
    @"<p:c></p:c><!--x--></a>",
    "the canonical form orders attributes and keeps comments");
  PASS_EQUAL([d canonicalXMLStringPreservingComments: NO],
    @"<a xmlns=\"urn:d\" xmlns:p=\"urn:p\" k=\"2\" p:k=\"1\"><b>t</b>"
    @"<p:c></p:c></a>", "or drops them");

  v = [[[NSXMLDocument alloc] initWithXMLString:
    @"<!DOCTYPE r [<!ELEMENT r (i)*><!ELEMENT i EMPTY>]><r><i/></r>"
    options: 0 error: &err] autorelease];
  PASS([v validateAndReturnError: &err], "a valid document validates");
  [[v rootElement] addChild: [NSXMLElement elementWithName: @"x"]];
  err = nil;
  PASS(NO == [v validateAndReturnError: &err] && err != nil,
    "an element the DTD does not allow makes it invalid");

  d = [[[NSXMLDocument alloc] initWithXMLString: @"<a>\xC3\xA9</a>"
					options: 0
					  error: NULL] autorelease];
  [d setCharacterEncoding: @"ISO-8859-1"];
  data = [d XMLData];
  s = [[[NSString alloc] initWithData: data
			     encoding: NSISOLatin1StringEncoding] autorelease];
  PASS([s hasSuffix: @"<a>é</a>\n"] && [data length] == [s length],
    "XMLData is in the document's encoding");
#endif
  END_SET("NSXMLDocument services")
  return 0;
}
