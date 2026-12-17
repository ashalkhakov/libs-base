/* Inmplementation for NSXMLDTD for GNUStep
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

#define GSInternal	NSXMLDTDInternal

#import "NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLDTD)

static NSMutableDictionary	*predefinedEntities = nil;

@implementation NSXMLDTD (Private)

- (BOOL) _acceptsChild: (NSXMLNode*)aNode
{
  switch ([aNode kind])
    {
      case NSXMLEntityDeclarationKind:
      case NSXMLElementDeclarationKind:
      case NSXMLNotationDeclarationKind:
      case NSXMLAttributeDeclarationKind:
      case NSXMLCommentKind:
      case NSXMLProcessingInstructionKind:
	return YES;
      default:
	return NO;
    }
}

- (void) _appendXMLToString: (NSMutableString*)string
		    options: (NSUInteger)theOptions
{
  NSEnumerator	*e = [internal->children objectEnumerator];
  NSXMLNode	*child;

  while ((child = [e nextObject]) != nil)
    {
      [string appendString: @"    "];
      [child _appendXMLToString: string options: theOptions];
      [string appendString: @"\n"];
    }
}

- (NSString*) _documentTypeDeclaration
{
  NSMutableString	*s = [NSMutableString string];
  NSString		*n = [self name];

  [s appendFormat: @"<!DOCTYPE %@", (n == nil) ? @"" : n];
  if (internal->publicID != nil)
    {
      [s appendFormat: @" PUBLIC \"%@\" \"%@\"", internal->publicID,
	(internal->systemID == nil) ? @"" : internal->systemID];
    }
  else if (internal->systemID != nil)
    {
      [s appendFormat: @" SYSTEM \"%@\"", internal->systemID];
    }
  if ([internal->children count] > 0)
    {
      [s appendString: @" [\n"];
      [self _appendXMLToString: s options: 0];
      [s appendString: @"]"];
    }
  [s appendString: @">\n"];
  return s;
}

/* The first child of the given kind and name (and element name, for an
 * attribute declaration).
 */
- (NSXMLDTDNode*) _declarationOfKind: (NSXMLNodeKind)theKind
				name: (NSString*)name
			 elementName: (NSString*)elementName
{
  NSEnumerator	*e = [internal->children objectEnumerator];
  NSXMLDTDNode	*child;

  while ((child = [e nextObject]) != nil)
    {
      if ([child kind] == theKind && [[child name] isEqualToString: name]
	&& (elementName == nil
	  || [[child _elementName] isEqualToString: elementName]))
	{
	  return child;
	}
    }
  return nil;
}

@end

@implementation NSXMLDTD

+ (void) initialize
{
  if (self == [NSXMLDTD class])
    {
      NSDictionary	*values;
      NSEnumerator	*e;
      NSString		*key;
      NSXMLDTDNode	*node;

      values = [NSDictionary dictionaryWithObjectsAndKeys:
	@"<", @"lt", @">", @"gt", @"&", @"amp", @"\"", @"quot", @"'", @"apos",
	nil];
      predefinedEntities = [NSMutableDictionary new];
      e = [values keyEnumerator];
      while ((key = [e nextObject]) != nil)
	{
	  node = [[NSXMLDTDNode alloc]
	    initWithKind: NSXMLEntityDeclarationKind];
	  [node setName: key];
	  [node setStringValue: [values objectForKey: key]];
	  [node setDTDKind: NSXMLEntityPredefined];
	  [predefinedEntities setObject: node forKey: key];
	  RELEASE(node);
	}
    }
}

+ (NSXMLDTDNode*) predefinedEntityDeclarationForName: (NSString*)name
{
  return [predefinedEntities objectForKey: name];
}

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
      RELEASE(internal->publicID);
      RELEASE(internal->systemID);
    }
  DEALLOC
}

- (void) addChild: (NSXMLNode*)child
{
  [self insertChild: child atIndex: [self childCount]];
}

- (NSXMLDTDNode*) attributeDeclarationForName: (NSString*)name
                                  elementName: (NSString*)elementName
{
  return [self _declarationOfKind: NSXMLAttributeDeclarationKind
			     name: name
		      elementName: elementName];
}

- (NSXMLDTDNode*) elementDeclarationForName: (NSString*)name
{
  return [self _declarationOfKind: NSXMLElementDeclarationKind
			     name: name
		      elementName: nil];
}

- (NSXMLDTDNode*) entityDeclarationForName: (NSString*)name
{
  return [self _declarationOfKind: NSXMLEntityDeclarationKind
			     name: name
		      elementName: nil];
}

- (NSXMLDTDNode*) notationDeclarationForName: (NSString*)name
{
  return [self _declarationOfKind: NSXMLNotationDeclarationKind
			     name: name
		      elementName: nil];
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLDTD);
}

- (id) copyWithZone: (NSZone*)zone
{
  NSXMLDTD	*c = [super copyWithZone: zone];

  [c setPublicID: internal->publicID];
  [c setSystemID: internal->systemID];
  return c;
}

- (id) init
{
  return [self initWithKind: NSXMLDTDKind options: 0];
}

- (id) initWithContentsOfURL: (NSURL*)url
                     options: (NSUInteger)mask
                       error: (NSError**)error
{
  NSData	*data;
  NSXMLDTD	*doc;

  data = [NSData dataWithContentsOfURL: url];
  if (data == nil)
    {
      DESTROY(self);
      return nil;
    }
  doc = [self initWithData: data options: mask error: error];
  [doc setURI: [url absoluteString]];
  return doc;
}

- (id) initWithData: (NSData*)data
            options: (NSUInteger)mask
              error: (NSError**)error
{
  if ((self = [self initWithKind: NSXMLDTDKind options: mask]) != nil)
    {
      if (NO == [GSXMLLibxml readDTDData: data
				 options: mask
				 intoDTD: self
				   error: error])
	{
	  DESTROY(self);
	}
    }
  return self;
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  if (NSXMLDTDKind == theKind)
    {
      self = [super initWithKind: theKind options: theOptions];
    }
  else
    {
      RELEASE(self);
      /* This cast is here to keep clang quite that expects an init* method to
       * return an object of the same class, which is not true here.
       */
      self = (NSXMLDTD*)[[NSXMLNode alloc] initWithKind: theKind
                                                options: theOptions];
    }
  return self;
}

- (void) insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  [self _insertChild: child atIndex: index];
}

- (void) insertChildren: (NSArray*)children atIndex: (NSUInteger)index
{
  NSEnumerator	*enumerator = [children objectEnumerator];
  NSXMLNode	*child;

  while ((child = [enumerator nextObject]) != nil)
    {
      [self insertChild: child atIndex: index++];
    }
}

- (NSString*) publicID
{
  return internal->publicID;
}

- (void) removeChildAtIndex: (NSUInteger)index
{
  [self _removeChildAtIndex: index];
}

- (void) replaceChildAtIndex: (NSUInteger)index withNode: (NSXMLNode*)theNode
{
  [self insertChild: theNode atIndex: index];
  [self removeChildAtIndex: index + 1];
}

- (void) setChildren: (NSArray*)children
{
  [self _setChildren: children];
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
