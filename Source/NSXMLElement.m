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
  if (internal->attributes == nil)
    {
      internal->attributes = [NSMutableArray new];
    }
  [internal->attributes addObject: attribute];
  [attribute _setParent: self];
}

- (void) _appendNamespace: (NSXMLNode*)aNamespace
{
  if (internal->namespaces == nil)
    {
      internal->namespaces = [NSMutableArray new];
    }
  [internal->namespaces addObject: aNamespace];
  [aNamespace _setParent: self];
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
  NSString	*n = [self name];
  NSEnumerator	*e;
  NSXMLNode	*node;

  if (n == nil)
    {
      n = @"";
    }
  [string appendFormat: @"<%@", n];
  e = [internal->namespaces objectEnumerator];
  while ((node = [e nextObject]) != nil)
    {
      [string appendString: @" "];
      [node _appendXMLToString: string options: theOptions];
    }
  e = [internal->attributes objectEnumerator];
  while ((node = [e nextObject]) != nil)
    {
      [string appendString: @" "];
      [node _appendXMLToString: string options: theOptions];
    }
  if ([internal->children count] == 0)
    {
      if (0 == (theOptions & NSXMLNodeExpandEmptyElement)
	&& ((theOptions | internal->options) & NSXMLNodeCompactEmptyElement))
	{
	  [string appendString: @"/>"];
	}
      else
	{
	  [string appendFormat: @"></%@>", n];
	}
      return;
    }
  [string appendString: @">"];
  if ([self _appendChildrenToString: string options: theOptions])
    {
      NSUInteger	count = [self _indentation];

      [string appendString: @"\n"];
      while (count-- > 0)
	{
	  [string appendString: @" "];
	}
    }
  [string appendFormat: @"</%@>", n];
}

- (void) _detachChild: (NSXMLNode*)child
{
  NSMutableArray	*list = nil;
  NSUInteger		index;

  if ([child kind] == NSXMLAttributeKind)
    {
      list = internal->attributes;
    }
  else if ([child kind] == NSXMLNamespaceKind)
    {
      list = internal->namespaces;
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

      e = [internal->attributes objectEnumerator];
      while ((node = [e nextObject]) != nil)
	{
	  [node _setParent: nil];
	}
      e = [internal->namespaces objectEnumerator];
      while ((node = [e nextObject]) != nil)
	{
	  [node _setParent: nil];
	}
      DESTROY(internal->attributes);
      DESTROY(internal->namespaces);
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

  e = [internal->namespaces objectEnumerator];
  while ((node = [e nextObject]) != nil)
    {
      node = [node copyWithZone: zone];
      [c _appendNamespace: node];
      RELEASE(node);
    }
  e = [internal->attributes objectEnumerator];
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
      NSXMLNode	*theirs = [other attributeForName: [attribute name]];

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
  if (internal->URI != nil)
    {
      return ([internal->URI length] == 0) ? nil : internal->URI;
    }
  return [self _URIForPrefix: [self prefix]];
}

- (NSArray*) elementsForName: (NSString*)name
{
  NSMutableArray	*results = [NSMutableArray array];
  NSEnumerator		*e = [internal->children objectEnumerator];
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
  NSEnumerator		*e = [internal->children objectEnumerator];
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
      [NSException raise: NSInvalidArgumentException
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
      if ([[old stringValue] isEqualToString: [attribute stringValue]])
	{
	  return;
	}
      [old detach];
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

  while ([internal->attributes count] > 0)
    {
      [[internal->attributes lastObject] detach];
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

  while ([internal->attributes count] > 0)
    {
      [[internal->attributes lastObject] detach];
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
  if (internal->attributes == nil)
    {
      return nil;
    }
  return AUTORELEASE([internal->attributes copy]);
}

- (NSXMLNode*) attributeForName: (NSString*)name
{
  NSEnumerator	*e = [internal->attributes objectEnumerator];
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
  NSEnumerator	*e = [internal->attributes objectEnumerator];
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
      [NSException raise: NSInvalidArgumentException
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
      [old detach];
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

  while ([internal->namespaces count] > 0)
    {
      [[internal->namespaces lastObject] detach];
    }
  while ((aNamespace = [en nextObject]) != nil)
    {
      [self addNamespace: aNamespace];
    }
}

- (NSArray*) namespaces
{
  if (internal->namespaces == nil)
    {
      return [NSArray array];
    }
  return AUTORELEASE([internal->namespaces copy]);
}

- (NSXMLNode*) namespaceForPrefix: (NSString*)name
{
  NSEnumerator	*e = [internal->namespaces objectEnumerator];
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
  [self insertChild: theNode atIndex: index];
  [self removeChildAtIndex: index + 1];
}

- (void) normalizeAdjacentTextNodesPreservingCDATA: (BOOL)preserve
{
  NSUInteger	i = 0;

  while (i < [self childCount])
    {
      NSXMLNode	*child = [self childAtIndex: i];

      if ([child kind] == NSXMLElementKind)
	{
	  [(NSXMLElement*)child normalizeAdjacentTextNodesPreservingCDATA:
	    preserve];
	}
      else if ([child kind] == NSXMLTextKind
	&& !(preserve && ([child _options] & NSXMLNodeIsCDATA)))
	{
	  NSMutableString	*text = nil;

	  while (i + 1 < [self childCount])
	    {
	      NSXMLNode	*next = [self childAtIndex: i + 1];

	      if ([next kind] != NSXMLTextKind
		|| (preserve && ([next _options] & NSXMLNodeIsCDATA)))
		{
		  break;
		}
	      if (text == nil)
		{
		  text = [NSMutableString stringWithString: [child stringValue]];
		}
	      [text appendString: [next stringValue]];
	      [self removeChildAtIndex: i + 1];
	    }
	  if (text != nil)
	    {
	      [child setStringValue: text];
	      [child _setOptions: [child _options] & ~NSXMLNodeIsCDATA];
	    }
	}
      i++;
    }
}

@end
