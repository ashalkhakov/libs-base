#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  START_SET("NSXMLNode object values")
  NSXMLNode	*t = [NSXMLNode textWithStringValue: @"x"];
  NSXMLElement	*m;
  NSXMLElement	*e;

  [t setObjectValue: [NSNumber numberWithDouble: 3.5]];
  PASS_EQUAL([t stringValue], @"3.5E0", "a number is written as a double");
  [t setObjectValue: [NSNumber numberWithInt: 0]];
  PASS_EQUAL([t stringValue], @"0E0", "zero has an exponent");
  [t setObjectValue: [NSNumber numberWithDouble: -0.001]];
  PASS_EQUAL([t stringValue], @"-1E-3", "a small negative number");
  [t setObjectValue: [NSNumber numberWithInt: 123456789]];
  PASS_EQUAL([t stringValue], @"1.23456789E8", "a large integer");
  [t setObjectValue: [NSDate dateWithTimeIntervalSince1970: 3600.5]];
  PASS_EQUAL([t stringValue], @"1970-01-01T01:00:00",
    "a date is written in UTC to the second");
  [t setObjectValue: [@"ab" dataUsingEncoding: NSUTF8StringEncoding]];
  PASS_EQUAL([t stringValue], @"YWI=", "data is written in base64");
  [t setObjectValue: [NSURL URLWithString: @"http://a/b"]];
  PASS_EQUAL([t stringValue], @"http://a/b", "a URL is written as a string");

  m = [NSXMLElement elementWithName: @"m"];
  [m addChild: [NSXMLNode textWithStringValue: @"a"]];
  [m addChild: [NSXMLNode commentWithStringValue: @"c"]];
  [m addChild: [NSXMLNode processingInstructionWithName: @"pi"
					    stringValue: @"p"]];
  [m addChild: [NSXMLElement elementWithName: @"i" stringValue: @"b"]];
  PASS_EQUAL([m stringValue], @"acpb",
    "an element's string value is the text below it");
  PASS_EQUAL([m objectValue], @"acpb",
    "and so is its object value");

  e = [NSXMLElement elementWithName: @"e"];
  [e setStringValue: @"hello"];
  PASS([e childCount] == 1, "a string value is one text node");
  [e setStringValue: @"a&lt;b" resolvingEntities: YES];
  PASS_EQUAL([e stringValue], @"a<b", "entities are resolved when asked");
  [e setStringValue: @"a&lt;b" resolvingEntities: NO];
  PASS_EQUAL([e stringValue], @"a&lt;b", "and kept when not");
  [e setStringValue: @"&#65;&#x42;" resolvingEntities: YES];
  PASS_EQUAL([e stringValue], @"AB", "character references are resolved");
  END_SET("NSXMLNode object values")
  return 0;
}
