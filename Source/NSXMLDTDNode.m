/* Implementation for NSXMLDTDNode for GNUStep
   Copyright (C) 2008 Free Software Foundation, Inc.

   Written by:  Richard Frith-Macdonald <rfm@gnu.org>
   Created: September 2008

   This file is part of the GNUstep Base Library.

   This library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 3 of the License, or (at your option) any later version.
   
   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Lesser General Public License for more details.

   You should have received a copy of the GNU Lesser General Public
   License along with this library; if not, write to the Free
   Software Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
*/

#import "common.h"

#define GSInternal	NSXMLDTDNodeInternal

#import	"NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLDTDNode)

static NSString *
quoted(NSString *s)
{
  if ([s rangeOfString: @"\""].length > 0)
    {
      if ([s rangeOfString: @"'"].length == 0)
	{
	  return [NSString stringWithFormat: @"'%@'", s];
	}
      s = [s stringByReplacingOccurrencesOfString: @"\""
				       withString: @"&#34;"];
    }
  return [NSString stringWithFormat: @"\"%@\"", s];
}

@implementation NSXMLDTDNode (Private)

- (void) _appendXMLToString: (NSMutableString*)string
		    options: (NSUInteger)theOptions
{
  NSString	*n = [self name];
  NSString	*value = [self stringValue];

  if (n == nil)
    {
      n = @"";
    }
  switch (internal->kind)
    {
      case NSXMLElementDeclarationKind:
	if ([value length] == 0)
	  {
	    if (internal->DTDKind == NSXMLElementDeclarationEmptyKind)
	      {
		value = @"EMPTY";
	      }
	    else if (internal->DTDKind == NSXMLElementDeclarationAnyKind)
	      {
		value = @"ANY";
	      }
	  }
	[string appendFormat: @"<!ELEMENT %@ %@>", n, value];
	break;

      case NSXMLAttributeDeclarationKind:
	[string appendFormat: @"<!ATTLIST %@ %@ %@>",
	  (internal->elementName == nil) ? @"" : internal->elementName, n,
	  (internal->content == nil) ? @"CDATA #IMPLIED" : internal->content];
	break;

      case NSXMLEntityDeclarationKind:
	[string appendString: @"<!ENTITY "];
	if (internal->DTDKind == NSXMLEntityParameterKind)
	  {
	    [string appendString: @"% "];
	  }
	[string appendString: n];
	if (internal->publicID != nil)
	  {
	    [string appendFormat: @" PUBLIC %@ %@", quoted(internal->publicID),
	      quoted((internal->systemID == nil) ? @"" : internal->systemID)];
	  }
	else if (internal->systemID != nil)
	  {
	    [string appendFormat: @" SYSTEM %@", quoted(internal->systemID)];
	  }
	else
	  {
	    [string appendFormat: @" %@", quoted(value)];
	  }
	if (internal->notationName != nil)
	  {
	    [string appendFormat: @" NDATA %@", internal->notationName];
	  }
	[string appendString: @">"];
	break;

      case NSXMLNotationDeclarationKind:
	[string appendFormat: @"<!NOTATION %@", n];
	if (internal->publicID != nil)
	  {
	    [string appendFormat: @" PUBLIC %@", quoted(internal->publicID)];
	    if (internal->systemID != nil)
	      {
		[string appendFormat: @" %@", quoted(internal->systemID)];
	      }
	  }
	else
	  {
	    [string appendFormat: @" SYSTEM %@",
	      quoted((internal->systemID == nil) ? @"" : internal->systemID)];
	  }
	[string appendString: @">"];
	break;

      default:
	[super _appendXMLToString: string options: theOptions];
	break;
    }
}

- (NSString*) _content
{
  return internal->content;
}

- (NSString*) _elementName
{
  return internal->elementName;
}

- (void) _setContent: (NSString*)aString
{
  ASSIGNCOPY(internal->content, aString);
}

- (void) _setElementName: (NSString*)aName
{
  ASSIGNCOPY(internal->elementName, aName);
}

@end

@implementation NSXMLDTDNode

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
      RELEASE(internal->publicID);
      RELEASE(internal->systemID);
      RELEASE(internal->notationName);
      RELEASE(internal->elementName);
      RELEASE(internal->content);
    }
  DEALLOC
}

- (id) copyWithZone: (NSZone*)zone
{
  NSXMLDTDNode	*c = [super copyWithZone: zone];

  [c setDTDKind: internal->DTDKind];
  [c setPublicID: internal->publicID];
  [c setSystemID: internal->systemID];
  [c setNotationName: internal->notationName];
  [c _setElementName: internal->elementName];
  [c _setContent: internal->content];
  return c;
}

- (NSXMLDTDNodeKind) DTDKind
{
  return internal->DTDKind;
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLDTDNode);
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  if (NSXMLEntityDeclarationKind == theKind
    || NSXMLElementDeclarationKind == theKind
    || NSXMLNotationDeclarationKind == theKind
    || NSXMLAttributeDeclarationKind == theKind)
    {
      self = [super initWithKind: theKind options: theOptions];
    }
  else
    {
      RELEASE(self);
      /* This cast is here to keep clang quite that expects an init* method to
       * return an object of the same class, which is not true here.
       */
      self = (NSXMLDTDNode*)[[NSXMLNode alloc] initWithKind: theKind
                                                    options: theOptions];
    }
  return self;
}

- (id) initWithXMLString: (NSString*)string
{
  NSXMLDTDNode	*node = [GSXMLLibxml DTDNodeWithXMLString: string];

  RELEASE(self);
  return RETAIN(node);
}

- (BOOL) isExternal
{
  return (internal->systemID != nil) ? YES : NO;
}

- (NSString*) notationName
{
  return internal->notationName;
}

- (NSString*) publicID
{
  return internal->publicID;
}

- (void) setDTDKind: (NSXMLDTDNodeKind)nodeKind
{
  internal->DTDKind = nodeKind;
}

- (void) setNotationName: (NSString*)notationName
{
  ASSIGNCOPY(internal->notationName, notationName);
}

- (void) setPublicID: (NSString*)publicID
{
  ASSIGNCOPY(internal->publicID, publicID);
}

- (void) setSystemID: (NSString*)systemID
{
  ASSIGNCOPY(internal->systemID, systemID);
}

- (NSString*) systemID
{
  return internal->systemID;
}

@end
