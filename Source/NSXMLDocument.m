/* Implementation for NSXMLDocument for GNUStep
   Copyright (C) 2008 Free Software Foundation, Inc.

   Written by:  Richard Frith-Macdonald <rfm@gnu.org>
   Written by:  Gregory John Casamento <greg.casamento@gmail.com>
   Created/Modified: September 2008,2012
      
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

#define GSInternal	NSXMLDocumentInternal

#import "NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLDocument)

#import "Foundation/NSError.h"
#import "Foundation/FoundationErrors.h"
#import "GNUstepBase/GSMime.h"

@implementation NSXMLDocument (Private)

- (BOOL) _acceptsChild: (NSXMLNode*)aNode
{
  switch ([aNode kind])
    {
      case NSXMLElementKind:
	return [self rootElement] == nil;
      case NSXMLCommentKind:
      case NSXMLProcessingInstructionKind:
	return YES;
      default:
	return NO;
    }
}

- (void) _appendStringValueToString: (NSMutableString*)string
{
  NSEnumerator	*e = [internal->children objectEnumerator];
  NSXMLNode	*child;

  while ((child = [e nextObject]) != nil)
    {
      [child _appendStringValueToString: string];
    }
}

- (void) _appendXMLToString: (NSMutableString*)string
		    options: (NSUInteger)theOptions
{
  BOOL		pretty = (theOptions & NSXMLNodePrettyPrint) ? YES : NO;
  NSEnumerator	*e;
  NSXMLNode	*child;

  if (internal->contentKind == NSXMLDocumentTextKind)
    {
      [self _appendStringValueToString: string];
      return;
    }
  if (internal->version != nil || internal->encoding != nil
    || internal->standalone == 1)
    {
      [string appendFormat: @"<?xml version=\"%@\"",
	(internal->version == nil) ? @"1.0" : internal->version];
      if (internal->encoding != nil)
	{
	  [string appendFormat: @" encoding=\"%@\"", internal->encoding];
	}
      if (internal->standalone == 1)
	{
	  [string appendString: @" standalone=\"yes\""];
	}
      [string appendString: @"?>"];
    }
  if (internal->DTD != nil)
    {
      if ([string length] > 0)
	{
	  [string appendString: @"\n"];
	}
      [string appendString: [internal->DTD _documentTypeDeclaration]];
    }
  e = [internal->children objectEnumerator];
  while ((child = [e nextObject]) != nil)
    {
      if (pretty && NO == [string hasSuffix: @"\n"])
	{
	  [string appendString: @"\n"];
	}
      [child _appendXMLToString: string options: theOptions];
    }
}

- (void) _setVersionString: (NSString*)aString
{
  ASSIGNCOPY(internal->version, aString);
}

- (void) _setStandaloneValue: (NSInteger)value
{
  internal->standalone = value;
}

@end

@implementation	NSXMLDocument

+ (Class) replacementClassForClass: (Class)cls
{
  return cls;
}

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
      RELEASE(internal->MIMEType);
      RELEASE(internal->encoding);
      RELEASE(internal->version);
      RELEASE(internal->DTD);
    }
  DEALLOC
}

- (NSString*) characterEncoding
{
  return internal->encoding;
}

- (NSXMLDocumentContentKind) documentContentKind
{
  return internal->contentKind;
}

- (NSXMLDTD*) DTD
{
  return internal->DTD;
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLDocument);
}

- (id) init
{
  return [self initWithKind: NSXMLDocumentKind options: 0];
}

- (id) initWithContentsOfURL: (NSURL*)url
                     options: (NSUInteger)mask
                       error: (NSError**)error
{
  NSData	*data;
  NSXMLDocument	*doc;

  data = [NSData dataWithContentsOfURL: url];
  if (data == nil)
    {
      DESTROY(self);
      if (error != NULL)
	{
	  *error = [NSError errorWithDomain: NSCocoaErrorDomain
				       code: NSFileReadUnknownError
				   userInfo: nil];
	}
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
  if (nil == data)
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
		  format: @"[NSXMLDocument-%@] nil argument",
		   NSStringFromSelector(_cmd)];
    }
  if (![data isKindOfClass: [NSData class]])
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
		  format: @"[NSXMLDocument-%@] non data argument",
		   NSStringFromSelector(_cmd)];
    }
  if ((self = [self initWithKind: NSXMLDocumentKind options: 0]) != nil)
    {
      if (NO == [GSXMLLibxml readData: data
			      options: mask
			 intoDocument: self
				error: error])
	{
	  DESTROY(self);
	  return nil;
	}
      if (mask & NSXMLDocumentValidate)
        {
          [self validateAndReturnError: error];
        }
    }
  return self;
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  if (NSXMLDocumentKind == theKind)
    {
      self = [super initWithKind: theKind options: theOptions];
      if (self != nil)
	{
	  internal->standalone = -1;
	}
    }
  else
    {
      RELEASE(self);
      /* This cast is here to keep clang quite that expects an init* method to
       * return an object of the same class, which is not true here.
       */
      self = (NSXMLDocument*)[[NSXMLNode alloc] initWithKind: theKind
                                                     options: theOptions];
    }
  return self;
}

- (id) initWithRootElement: (NSXMLElement*)element
{
  self = [self initWithKind: NSXMLDocumentKind options: 0];
  if (self != nil)
    {
      NS_DURING
        [self setRootElement: (NSXMLNode*)element];
      NS_HANDLER
	RELEASE(self);
	[localException raise];
      NS_ENDHANDLER
    }
  return self;
}

- (id) initWithXMLString: (NSString*)string
                 options: (NSUInteger)mask
                   error: (NSError**)error
{
  if (nil == string)
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
                  format: @"[NSXMLDocument-%@] nil argument",
                   NSStringFromSelector(_cmd)];
    }
  if (NO == [string isKindOfClass: [NSString class]])
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
		  format: @"[NSXMLDocument-%@] invalid argument",
                   NSStringFromSelector(_cmd)];
    }
  return [self initWithData: [string dataUsingEncoding: NSUTF8StringEncoding]
                    options: mask
                      error: error];
}

- (BOOL) isStandalone
{
  return (internal->standalone == 1);
}

- (NSString*) MIMEType
{
  return internal->MIMEType;
}

- (NSXMLElement*) rootElement
{
  NSEnumerator	*e = [internal->children objectEnumerator];
  NSXMLNode	*child;

  while ((child = [e nextObject]) != nil)
    {
      if ([child kind] == NSXMLElementKind)
	{
	  return (NSXMLElement*)child;
	}
    }
  return nil;
}

- (void) setCharacterEncoding: (NSString*)encoding
{
  ASSIGNCOPY(internal->encoding, encoding);
}

- (void) setDocumentContentKind: (NSXMLDocumentContentKind)theContentKind
{
  internal->contentKind = theContentKind;
}

- (void) setDTD: (NSXMLDTD*)documentTypeDeclaration
{
  ASSIGN(internal->DTD, documentTypeDeclaration);
}

- (void) setMIMEType: (NSString*)theMIMEType
{
  ASSIGNCOPY(internal->MIMEType, theMIMEType);
}

- (void) setRootElement: (NSXMLNode*)root
{
  if (root == nil)
    {
      return;
    }
  if ([root parent] != nil)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"%@ cannot be used as root of %@",
		   root,
		   self];
    }
  [self setChildren: nil];
  [self addChild: root];
}

- (void) setStandalone: (BOOL)standalone
{
  internal->standalone = standalone ? 1 : 0;
}

- (void) setURI: (NSString*)URI
{
  ASSIGNCOPY(internal->URI, URI);
}

- (NSString*) URI
{
  return internal->URI;
}

- (void) setVersion: (NSString*)version
{
  if (version == nil || [version isEqualToString: @"1.0"]
    || [version isEqualToString: @"1.1"])
    {
      ASSIGNCOPY(internal->version, version);
    }
  else
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"Bad XML version (%@)", version];
    }
}

- (NSString*) version
{
  return internal->version;
}

- (NSString*) stringValue
{
  NSMutableString	*s = [NSMutableString string];

  [self _appendStringValueToString: s];
  return s;
}

- (void) insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  if ([child kind] == NSXMLElementKind && [self rootElement] != nil
    && [child parent] == nil)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[NSXMLDocument-%@] a document has one root element",
	NSStringFromSelector(_cmd)];
    }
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

- (void) removeChildAtIndex: (NSUInteger)index
{
  [self _removeChildAtIndex: index];
}

- (void) setChildren: (NSArray*)children
{
  [self _setChildren: children];
}

- (void) addChild: (NSXMLNode*)child
{
  [self insertChild: child atIndex: [self childCount]];
}

- (void) replaceChildAtIndex: (NSUInteger)index withNode: (NSXMLNode*)theNode
{
  NSXMLNode	*old = [self childAtIndex: index];

  if ([theNode kind] == NSXMLElementKind && [old kind] == NSXMLElementKind)
    {
      RETAIN(old);
      [self removeChildAtIndex: index];
      NS_DURING
	[self insertChild: theNode atIndex: index];
      NS_HANDLER
	[self _insertChild: old atIndex: index];
	RELEASE(old);
	[localException raise];
      NS_ENDHANDLER
      RELEASE(old);
      return;
    }
  [self insertChild: theNode atIndex: index];
  [self removeChildAtIndex: index + 1];
}

- (NSData*) XMLData
{
  return [self XMLDataWithOptions: NSXMLNodeOptionsNone];
}

- (NSData *) XMLDataWithOptions: (NSUInteger)theOptions
{
  NSString		*xmlString = [self XMLStringWithOptions: theOptions];
  NSStringEncoding	enc = NSUTF8StringEncoding;
  NSData		*data = nil;

  if (internal->encoding != nil)
    {
      enc = [GSMimeDocument encodingFromCharset: internal->encoding];
      if (enc == 0)
	{
	  enc = NSUTF8StringEncoding;
	}
    }
  data = [xmlString dataUsingEncoding: enc allowLossyConversion: NO];
  if (data == nil)
    {
      data = [xmlString dataUsingEncoding: NSUTF8StringEncoding];
    }
  return data;
}

- (id) objectByApplyingXSLT: (NSData*)xslt
                  arguments: (NSDictionary*)arguments
                      error: (NSError**)error
{
  return [GSXMLLibxml objectByApplyingXSLT: xslt
				 arguments: arguments
				toDocument: self
				     error: error];
}

- (id) objectByApplyingXSLTString: (NSString*)xslt
                        arguments: (NSDictionary*)arguments
                            error: (NSError**)error
{
  NSData	*data = [xslt dataUsingEncoding: NSUTF8StringEncoding];

  return [self objectByApplyingXSLT: data
			  arguments: arguments
			      error: error];
}

- (id) objectByApplyingXSLTAtURL: (NSURL*)xsltURL
                       arguments: (NSDictionary*)arguments
                           error: (NSError**)error
{
  NSData	*data = [NSData dataWithContentsOfURL: xsltURL];

  return [self objectByApplyingXSLT: data
			  arguments: arguments
			      error: error];
}

- (BOOL) validateAndReturnError: (NSError**)error
{
  return [GSXMLLibxml validateDocument: self error: error];
}

- (id) copyWithZone: (NSZone *)zone
{
  NSXMLDocument	*c = (NSXMLDocument*)[super copyWithZone: zone];
  NSXMLDTD	*dtd = [internal->DTD copyWithZone: zone];

  [c setMIMEType: [self MIMEType]];
  [c setDocumentContentKind: [self documentContentKind]];
  [c setCharacterEncoding: internal->encoding];
  [c _setVersionString: internal->version];
  [c _setStandaloneValue: internal->standalone];
  [c setDTD: dtd];
  RELEASE(dtd);
  return c;
}

- (BOOL) isEqual: (id)other
{
  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [NSXMLDocument class]])
    {
      return NO;
    }
  return [[self rootElement] isEqual: [other rootElement]];
}

@end
