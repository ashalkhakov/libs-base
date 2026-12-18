/* Implementation for NSXMLElement for GNUStep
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

#define GSInternal	NSXMLElementInternal

#import "NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLElement)

static NSString	*XMLNamespaceURI = @"http://www.w3.org/XML/1998/namespace";

@implementation NSXMLElement (Private)

- (BOOL) _acceptsChild: (NSXMLNode*)aNode
{
  switch ([aNode kind])
    {
      case NSXMLElementKind:
      case NSXMLTextKind:
      case NSXMLCommentKind:
      case NSXMLProcessingInstructionKind:
	return YES;
      default:
	return NO;
    }
}

- (void) _appendAttribute: (NSXMLNode*)attribute
{
  if (internal->attributeNodes == nil)
    {
      internal->attributeNodes = [NSMutableArray new];
    }
  [internal->attributeNodes addObject: attribute];
  [attribute _setParent: self];
}

- (void) _appendNamespace: (NSXMLNode*)aNamespace
{
  if (internal->namespaceNodes == nil)
    {
      internal->namespaceNodes = [NSMutableArray new];
    }
  [internal->namespaceNodes addObject: aNamespace];
  [aNamespace _setParent: self];
}

- (void) _appendStringValueToString: (NSMutableString*)string
{
  NSEnumerator	*e = [internal->childNodes objectEnumerator];
  NSXMLNode	*child;

  while ((child = [e nextObject]) != nil)
    {
      [child _appendStringValueToString: string];
    }
}

- (void) _detachChild: (NSXMLNode*)child
{
  NSMutableArray	*list = nil;
  NSUInteger		index;

  if ([child kind] == NSXMLAttributeKind)
    {
      list = internal->attributeNodes;
    }
  else if ([child kind] == NSXMLNamespaceKind)
    {
      list = internal->namespaceNodes;
    }
  if (list == nil)
    {
      [super _detachChild: child];
      return;
    }
  index = [list indexOfObjectIdenticalTo: child];
  if (index != NSNotFound)
    {
      AUTORELEASE(RETAIN(child));
      [child _setParent: nil];
      [list removeObjectAtIndex: index];
    }
}

- (void) _keepURIs
{
  NSEnumerator	*e;
  NSXMLNode	*child;

  if (NO == internal->hasURI)
    {
      NSString	*uri = [self URI];

      if (uri != nil)
	{
	  internal->hasURI = YES;
	  ASSIGNCOPY(internal->nodeURI, uri);
	}
    }
  e = [internal->childNodes objectEnumerator];
  while ((child = [e nextObject]) != nil)
    {
      if ([child kind] == NSXMLElementKind)
	{
	  [(NSXMLElement*)child _keepURIs];
	}
    }
}

- (void) _setParent: (NSXMLNode*)aNode
{
  NSString	*prefix = [self prefix];

  if (aNode == nil && [self parent] != nil)
    {
      [self _keepURIs];
    }
  [super _setParent: aNode];
  if (aNode != nil && NO == internal->hasURI
    && [aNode kind] == NSXMLElementKind
    && nil == [self namespaceForPrefix: prefix])
    {
      NSString	*uri = nil;

      if ([[aNode prefix] isEqualToString: prefix])
	{
	  uri = [aNode URI];
	}
      if (uri == nil)
	{
	  uri = [(NSXMLElement*)aNode _URIForPrefix: prefix];
	}
      if (uri != nil)
	{
	  internal->hasURI = YES;
	  ASSIGNCOPY(internal->nodeURI, uri);
	}
    }
}

- (NSString*) _URIForPrefix: (NSString*)prefix
{
  NSXMLNode	*node;

  if (prefix == nil)
    {
      prefix = @"";
    }
  if ([prefix isEqualToString: @"xml"])
    {
      return XMLNamespaceURI;
    }
  for (node = self; [node kind] == NSXMLElementKind; node = [node parent])
    {
      NSXMLNode	*ns = [(NSXMLElement*)node namespaceForPrefix: prefix];

      if (ns != nil)
	{
	  NSString	*uri = [ns stringValue];

	  return ([uri length] == 0) ? nil : uri;
	}
    }
  return nil;
}

@end

@implementation NSXMLElement

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
      NSEnumerator	*e;
      NSXMLNode		*node;

      e = [internal->attributeNodes objectEnumerator];
      while ((node = [e nextObject]) != nil)
	{
	  [node _setParent: nil];
	}
      e = [internal->namespaceNodes objectEnumerator];
      while ((node = [e nextObject]) != nil)
	{
	  [node _setParent: nil];
	}
      DESTROY(internal->attributeNodes);
      DESTROY(internal->namespaceNodes);
    }
  DEALLOC
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLElement);
}

- (id) init
{
  return [self initWithKind: NSXMLElementKind options: 0];
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  if (NSXMLElementKind == theKind)
    {
      return [super initWithKind: theKind options: theOptions];
    }
  else
    {
      RELEASE(self);
      /* This cast is here to keep clang quite that expects an init* method to
       * return an object of the same class, which is not true here.
       */
      return (NSXMLElement*)[[NSXMLNode alloc] initWithKind: theKind
                                                    options: theOptions];
    }
}

- (id) initWithName: (NSString*)name
{
  return [self initWithName: name URI: nil];
}

- (id) initWithName: (NSString*)name URI: (NSString*)URI
{
  if ((self = [self initWithKind: NSXMLElementKind]) != nil)
    {
      [self setName: name];
      if (URI != nil)
        {
          [self setURI: URI];
        }
    }
  return self;
}

- (id) initWithName: (NSString*)name stringValue: (NSString*)string
{
  if ((self = [self initWithName: name URI: nil]) != nil)
    {
      NSXMLNode *t;

      t = [[NSXMLNode alloc] initWithKind: NSXMLTextKind];
      [t setStringValue: string];
      [self addChild: t];
      RELEASE(t);
    }
  return self;
}

- (id) initWithXMLString: (NSString*)string
		   error: (NSError**)error
{
  NSXMLDocument	*tempDoc;

  tempDoc = [[NSXMLDocument alloc] initWithXMLString: string
					     options: 0
					       error: error];
  RELEASE(self);
  self = nil;
  if (tempDoc != nil)
    {
      self = RETAIN([tempDoc rootElement]);
      [self detach];
      RELEASE(tempDoc);
    }
  return self;
}

- (id) copyWithZone: (NSZone*)zone
{
  NSXMLElement	*c = [super copyWithZone: zone];
  NSEnumerator	*e;
  NSXMLNode	*node;

  e = [internal->namespaceNodes objectEnumerator];
  while ((node = [e nextObject]) != nil)
    {
      node = [node copyWithZone: zone];
      [c _appendNamespace: node];
      RELEASE(node);
    }
  e = [internal->attributeNodes objectEnumerator];
  while ((node = [e nextObject]) != nil)
    {
      node = [node copyWithZone: zone];
      [c _appendAttribute: node];
      RELEASE(node);
    }
  return c;
}

- (BOOL) isEqual: (id)other
{
  NSArray	*mine;
  NSEnumerator	*e;
  NSXMLNode	*attribute;

  if (NO == [super isEqual: other])
    {
      return NO;
    }
  if (other == self)
    {
      return YES;
    }
  mine = [self attributes];
  if ([mine count] != [[other attributes] count])
    {
      return NO;
    }
  e = [mine objectEnumerator];
  while ((attribute = [e nextObject]) != nil)
    {
      NSXMLNode	*theirs;

      theirs = [(NSXMLElement*)other attributeForName: [attribute name]];
      if (theirs == nil
	|| NO == [[attribute stringValue] isEqual: [theirs stringValue]])
	{
	  return NO;
	}
    }
  return YES;
}

- (id) objectValue
{
  return [self stringValue];
}

- (void) setObjectValue: (id)value
{
  NSXMLNode	*t;

  [self setChildren: nil];
  if (value != nil)
    {
      t = [[NSXMLNode alloc] initWithKind: NSXMLTextKind];
      [t setObjectValue: value];
      [self addChild: t];
      RELEASE(t);
    }
}

- (NSString*) stringValue
{
  NSMutableString	*s = [NSMutableString string];

  [self _appendStringValueToString: s];
  return s;
}

- (void) setStringValue: (NSString*)string resolvingEntities: (BOOL)resolve
{
  NSXMLNode	*t;

  [self setChildren: nil];
  if (string != nil)
    {
      t = [[NSXMLNode alloc] initWithKind: NSXMLTextKind];
      [t setStringValue: string resolvingEntities: resolve];
      [self addChild: t];
      RELEASE(t);
    }
}

- (NSString*) URI
{
  if (internal->hasURI)
    {
      return internal->nodeURI;
    }
  return [self _URIForPrefix: [self prefix]];
}

- (NSArray*) elementsForName: (NSString*)name
{
  NSMutableArray	*results = [NSMutableArray array];
  NSEnumerator		*e = [internal->childNodes objectEnumerator];
  NSXMLNode		*child;
  NSString		*prefix = [[self class] prefixForName: name];

  if ([prefix length] > 0)
    {
      NSString	*uri = [self _URIForPrefix: prefix];

      if (uri != nil)
	{
	  return [self elementsForLocalName: [[self class] localNameForName: name]
					URI: uri];
	}
    }
  else
    {
      return [self elementsForLocalName: name
				    URI: [self _URIForPrefix: @""]];
    }
  while ((child = [e nextObject]) != nil)
    {
      if ([child kind] == NSXMLElementKind
	&& [[child name] isEqualToString: name])
	{
	  [results addObject: child];
	}
    }
  return results;
}

- (NSArray*) elementsForLocalName: (NSString*)localName URI: (NSString*)URI
{
  NSMutableArray	*results = [NSMutableArray array];
  NSEnumerator		*e = [internal->childNodes objectEnumerator];
  NSXMLNode		*child;

  if ([URI length] == 0)
    {
      URI = nil;
    }
  while ((child = [e nextObject]) != nil)
    {
      if ([child kind] == NSXMLElementKind
	&& [[child localName] isEqualToString: localName])
	{
	  NSString	*uri = [child URI];

	  if ([uri length] == 0)
	    {
	      uri = nil;
	    }
	  if (uri == URI || [uri isEqualToString: URI])
	    {
	      [results addObject: child];
	    }
	}
    }
  return results;
}

- (void) addAttribute: (NSXMLNode*)attribute
{
  NSXMLNode	*old;

  if ([attribute kind] != NSXMLAttributeKind)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[%@-%@] not an attribute",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
    }
  if (nil != [attribute parent])
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"Tried to add attribute to multiple parents."];
    }
  old = [self attributeForName: [attribute name]];
  if (old != nil)
    {
      NSUInteger	index;

      if ([[old stringValue] isEqualToString: [attribute stringValue]])
	{
	  return;
	}
      index = [internal->attributeNodes indexOfObjectIdenticalTo: old];
      [old detach];
      [internal->attributeNodes insertObject: attribute atIndex: index];
      [attribute _setParent: self];
      return;
    }
  [self _appendAttribute: attribute];
}

- (void) removeAttributeForName: (NSString*)name
{
  [[self attributeForName: name] detach];
}

- (void) setAttributes: (NSArray*)attributes
{
  NSEnumerator	*enumerator = [attributes objectEnumerator];
  NSXMLNode	*attribute;

  while ([internal->attributeNodes count] > 0)
    {
      [[internal->attributeNodes lastObject] detach];
    }
  while ((attribute = [enumerator nextObject]) != nil)
    {
      [self addAttribute: attribute];
    }
}

- (void) setAttributesAsDictionary: (NSDictionary*)attributes
{
  [self setAttributesWithDictionary: attributes];
}

- (void) setAttributesWithDictionary: (NSDictionary*)attributes
{
  NSEnumerator	*en = [attributes keyEnumerator];
  NSString	*key;

  while ([internal->attributeNodes count] > 0)
    {
      [[internal->attributeNodes lastObject] detach];
    }
  while ((key = [en nextObject]) != nil)
    {
      id	value = [attributes objectForKey: key];
      NSString	*val = [value isKindOfClass: [NSString class]]
	? (NSString*)value : [value stringValue];
      NSXMLNode	*attribute = [NSXMLNode attributeWithName: key
					      stringValue: val];

      [self addAttribute: attribute];
    }
}

- (NSArray*) attributes
{
  if (internal->attributeNodes == nil)
    {
      return nil;
    }
  return AUTORELEASE([internal->attributeNodes copy]);
}

- (NSXMLNode*) attributeForName: (NSString*)name
{
  NSEnumerator	*e = [internal->attributeNodes objectEnumerator];
  NSXMLNode	*attribute;
  NSString	*prefix;

  while ((attribute = [e nextObject]) != nil)
    {
      if ([[attribute name] isEqualToString: name])
	{
	  return attribute;
	}
    }
  prefix = [[self class] prefixForName: name];
  if ([prefix length] > 0)
    {
      NSString	*uri = [self _URIForPrefix: prefix];

      if (uri != nil)
	{
	  return [self attributeForLocalName: [[self class] localNameForName: name]
					 URI: uri];
	}
    }
  return nil;
}

- (NSXMLNode*) attributeForLocalName: (NSString*)localName
                                 URI: (NSString*)URI
{
  NSEnumerator	*e = [internal->attributeNodes objectEnumerator];
  NSXMLNode	*attribute;

  if ([URI length] == 0)
    {
      URI = nil;
    }
  while ((attribute = [e nextObject]) != nil)
    {
      if ([[attribute localName] isEqualToString: localName])
	{
	  NSString	*uri = [attribute URI];

	  if ([uri length] == 0)
	    {
	      uri = nil;
	    }
	  if (uri == URI || [uri isEqualToString: URI])
	    {
	      return attribute;
	    }
	}
    }
  return nil;
}

- (void) addNamespace: (NSXMLNode*)aNamespace
{
  NSXMLNode	*old;

  if ([aNamespace kind] != NSXMLNamespaceKind)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[%@-%@] not a namespace",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
    }
  if (nil != [aNamespace parent])
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"Tried to add namespace to multiple parents."];
    }
  old = [self namespaceForPrefix: [aNamespace name]];
  if (old != nil)
    {
      NSUInteger	index;

      if ([[old stringValue] isEqualToString: [aNamespace stringValue]])
	{
	  return;
	}
      index = [internal->namespaceNodes indexOfObjectIdenticalTo: old];
      [old detach];
      [internal->namespaceNodes insertObject: aNamespace atIndex: index];
      [aNamespace _setParent: self];
      return;
    }
  [self _appendNamespace: aNamespace];
}

- (void) removeNamespaceForPrefix: (NSString*)name
{
  [[self namespaceForPrefix: name] detach];
}

- (void) setNamespaces: (NSArray*)namespaces
{
  NSEnumerator	*en = [namespaces objectEnumerator];
  NSXMLNode	*aNamespace;

  while ([internal->namespaceNodes count] > 0)
    {
      [[internal->namespaceNodes lastObject] detach];
    }
  while ((aNamespace = [en nextObject]) != nil)
    {
      [self addNamespace: aNamespace];
    }
}

- (NSArray*) namespaces
{
  if (internal->namespaceNodes == nil)
    {
      return [NSArray array];
    }
  return AUTORELEASE([internal->namespaceNodes copy]);
}

- (NSXMLNode*) namespaceForPrefix: (NSString*)name
{
  NSEnumerator	*e = [internal->namespaceNodes objectEnumerator];
  NSXMLNode	*aNamespace;

  if (name == nil)
    {
      name = @"";
    }
  while ((aNamespace = [e nextObject]) != nil)
    {
      if ([[aNamespace name] isEqualToString: name])
	{
	  return aNamespace;
	}
    }
  return nil;
}

- (NSXMLNode*) resolveNamespaceForName: (NSString*)name
{
  NSString	*prefix = [[self class] prefixForName: name];
  NSXMLNode	*node;

  if ([prefix isEqualToString: @"xml"])
    {
      return [NSXMLNode predefinedNamespaceForPrefix: prefix];
    }
  for (node = self; [node kind] == NSXMLElementKind; node = [node parent])
    {
      NSXMLNode	*ns = [(NSXMLElement*)node namespaceForPrefix: prefix];

      if (ns != nil)
	{
	  return ns;
	}
    }
  return nil;
}

- (NSString*) resolvePrefixForNamespaceURI: (NSString*)namespaceURI
{
  NSXMLNode	*node;

  if ([namespaceURI isEqualToString: XMLNamespaceURI])
    {
      return @"xml";
    }
  for (node = self; [node kind] == NSXMLElementKind; node = [node parent])
    {
      NSEnumerator	*e;
      NSXMLNode		*ns;

      e = [[(NSXMLElement*)node namespaces] objectEnumerator];
      while ((ns = [e nextObject]) != nil)
	{
	  if ([[ns stringValue] isEqualToString: namespaceURI])
	    {
	      return [ns name];
	    }
	}
    }
  return nil;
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
  if (theNode == [self childAtIndex: index])
    {
      return;
    }
  [self insertChild: theNode atIndex: index];
  [self removeChildAtIndex: index + 1];
}

/* Whether node is text that normalizing may join with the text around it.
 */
static BOOL
isJoinable(NSXMLNode *node, BOOL preserve)
{
  return ([node kind] == NSXMLTextKind
    && !(preserve && ([node _options] & NSXMLNodeIsCDATA))) ? YES : NO;
}

- (void) normalizeAdjacentTextNodesPreservingCDATA: (BOOL)preserve
{
  NSUInteger	i = 0;

  if ([self childCount] < 2)
    {
      return;
    }
  while (i < [self childCount])
    {
      NSXMLNode	*child = [self childAtIndex: i];

      if ([child kind] == NSXMLElementKind)
	{
	  [(NSXMLElement*)child normalizeAdjacentTextNodesPreservingCDATA:
	    preserve];
	  i++;
	}
      else if (isJoinable(child, preserve))
	{
	  NSMutableString	*text = [NSMutableString string];

	  while (i < [self childCount]
	    && isJoinable([self childAtIndex: i], preserve))
	    {
	      [text appendString: [[self childAtIndex: i] stringValue]];
	      [self removeChildAtIndex: i];
	    }
	  if ([text length] > 0)
	    {
	      NSXMLNode	*joined;

	      joined = [[NSXMLNode alloc] initWithKind: NSXMLTextKind];
	      [joined setStringValue: text];
	      [self insertChild: joined atIndex: i];
	      RELEASE(joined);
	      i++;
	    }
	}
      else
	{
	  i++;
	}
    }
}

@end
