/* Implementation for NSXMLNode for GNUStep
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

#define GSInternal	NSXMLNodeInternal

#import "Foundation/NSDate.h"
#import "Foundation/NSTimeZone.h"
#import "Foundation/NSValue.h"
#import "NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLNode)

static NSXMLNode	*predefinedNamespaces[5];
static NSString		*predefinedPrefixes[5] = {
  @"xml", @"xs", @"xsi", @"fn", @"local"
};
static NSString		*predefinedURIs[5] = {
  @"http://www.w3.org/XML/1998/namespace",
  @"http://www.w3.org/2001/XMLSchema",
  @"http://www.w3.org/2001/XMLSchema-instance",
  @"http://www.w3.org/2003/11/xpath-functions",
  @"http://www.w3.org/2003/11/xpath-local-functions"
};

NSString *
GSXMLEscapedString(NSString *string, unichar quote)
{
  NSUInteger		length = [string length];
  NSMutableString	*result = nil;
  NSUInteger		start = 0;
  NSUInteger		i;
  unichar		*chars;

  if (length == 0)
    {
      return @"";
    }
  chars = NSZoneMalloc(NSDefaultMallocZone(), length * sizeof(unichar));
  [string getCharacters: chars];
  for (i = 0; i < length; i++)
    {
      NSString	*entity = nil;

      switch (chars[i])
	{
	  case '&':	entity = @"&amp;"; break;
	  case '<':	entity = @"&lt;"; break;
	  case '>':	entity = @"&gt;"; break;
	  case '\r':	entity = @"&#13;"; break;
	  case '"':	if (quote == '"') entity = @"&quot;"; break;
	  case '\'':	if (quote == '\'') entity = @"&apos;"; break;
	  case '\n':	if (quote != 0) entity = @"&#10;"; break;
	  case '\t':	if (quote != 0) entity = @"&#9;"; break;
	}
      if (entity != nil)
	{
	  if (result == nil)
	    {
	      result = [NSMutableString stringWithCapacity: length + 8];
	    }
	  if (i > start)
	    {
	      [result appendString: [NSString stringWithCharacters: chars + start
							    length: i - start]];
	    }
	  [result appendString: entity];
	  start = i + 1;
	}
    }
  if (result != nil && start < length)
    {
      [result appendString: [NSString stringWithCharacters: chars + start
						    length: length - start]];
    }
  NSZoneFree(NSDefaultMallocZone(), chars);
  return (result == nil) ? string : (NSString*)result;
}

/* The string an object value stands for, written as XML Schema does.
 */
static NSString *
stringForObjectValue(id value)
{
  if (value == nil)
    {
      return @"";
    }
  if ([value isKindOfClass: [NSString class]])
    {
      return value;
    }
  if ([value isKindOfClass: [NSNumber class]])
    {
      double	d = [value doubleValue];
      NSString	*s;
      NSRange	e;
      NSString	*mantissa;
      int	exponent;

      if (d != d)
	{
	  return @"NaN";
	}
      if (d == 0.0)
	{
	  return @"0E0";
	}
      if (d > 0.0 && d * 0.5 == d)
	{
	  return @"INF";
	}
      if (d < 0.0 && d * 0.5 == d)
	{
	  return @"-INF";
	}
      s = [NSString stringWithFormat: @"%.15E", d];
      e = [s rangeOfString: @"E"];
      mantissa = [s substringToIndex: e.location];
      exponent = [[s substringFromIndex: NSMaxRange(e)] intValue];
      while ([mantissa hasSuffix: @"0"])
	{
	  mantissa = [mantissa substringToIndex: [mantissa length] - 1];
	}
      if ([mantissa hasSuffix: @"."])
	{
	  mantissa = [mantissa substringToIndex: [mantissa length] - 1];
	}
      return [NSString stringWithFormat: @"%@E%d", mantissa, exponent];
    }
  if ([value isKindOfClass: [NSDate class]])
    {
      return [value descriptionWithCalendarFormat: @"%Y-%m-%dT%H:%M:%S"
					 timeZone: [NSTimeZone timeZoneForSecondsFromGMT: 0]
					   locale: nil];
    }
  if ([value isKindOfClass: [NSData class]])
    {
      return [value base64EncodedStringWithOptions: 0];
    }
  if ([value isKindOfClass: [NSURL class]])
    {
      return [value absoluteString];
    }
  return [value description];
}

/* The string with entity and character references replaced by what they
 * stand for.
 */
static NSString *
stringResolvingEntities(NSString *string)
{
  NSMutableString	*result;
  NSRange		r;
  NSUInteger		pos = 0;

  if ([string rangeOfString: @"&"].length == 0)
    {
      return string;
    }
  result = [NSMutableString stringWithString: string];
  while ((r = [result rangeOfString: @"&" options: 0
    range: NSMakeRange(pos, [result length] - pos)]).length > 0)
    {
      NSRange	end = [result rangeOfString: @";" options: 0
	range: NSMakeRange(r.location, [result length] - r.location)];
      NSString	*ref;
      NSString	*value = nil;

      if (end.length == 0)
	{
	  break;
	}
      ref = [result substringWithRange:
	NSMakeRange(r.location + 1, end.location - r.location - 1)];
      if ([ref isEqualToString: @"lt"])		value = @"<";
      else if ([ref isEqualToString: @"gt"])	value = @">";
      else if ([ref isEqualToString: @"amp"])	value = @"&";
      else if ([ref isEqualToString: @"quot"])	value = @"\"";
      else if ([ref isEqualToString: @"apos"])	value = @"'";
      else if ([ref hasPrefix: @"#"] && [ref length] > 1)
	{
	  unsigned	c = 0;
	  const char	*s = [ref UTF8String] + 1;

	  if (*s == 'x' || *s == 'X')
	    {
	      c = (unsigned)strtoul(s + 1, NULL, 16);
	    }
	  else
	    {
	      c = (unsigned)strtoul(s, NULL, 10);
	    }
	  if (c > 0 && c <= 0x10FFFF)
	    {
	      if (c > 0xFFFF)
		{
		  unichar	pair[2];

		  c -= 0x10000;
		  pair[0] = 0xD800 + (c >> 10);
		  pair[1] = 0xDC00 + (c & 0x3FF);
		  value = [NSString stringWithCharacters: pair length: 2];
		}
	      else
		{
		  unichar	u = (unichar)c;

		  value = [NSString stringWithCharacters: &u length: 1];
		}
	    }
	}
      if (value == nil)
	{
	  pos = NSMaxRange(end);
	  continue;
	}
      [result replaceCharactersInRange:
	NSMakeRange(r.location, NSMaxRange(end) - r.location)
			    withString: value];
      pos = r.location + [value length];
    }
  return result;
}

static void
appendIndentation(NSMutableString *string, NSUInteger count)
{
  while (count-- > 0)
    {
      [string appendString: @" "];
    }
}

@implementation NSXMLNode (Private)

- (BOOL) _acceptsChild: (NSXMLNode*)aNode
{
  return NO;
}

- (void) _appendStringValueToString: (NSMutableString*)string
{
  [string appendString: [self stringValue]];
}

- (void) _appendXMLToString: (NSMutableString*)string
		    options: (NSUInteger)theOptions
{
  NSString	*value = [self stringValue];
  unichar	quote = '"';

  if ((theOptions | internal->options) & NSXMLNodeUseSingleQuotes)
    {
      quote = '\'';
    }
  switch (internal->kind)
    {
      case NSXMLTextKind:
	if (internal->options & NSXMLNodeIsCDATA)
	  {
	    [string appendString: @"<![CDATA["];
	    [string appendString: [value stringByReplacingOccurrencesOfString:
	      @"]]>" withString: @"]]]]><![CDATA[>"]];
	    [string appendString: @"]]>"];
	  }
	else
	  {
	    [string appendString: GSXMLEscapedString(value, 0)];
	  }
	break;

      case NSXMLCommentKind:
	[string appendFormat: @"<!--%@-->", value];
	break;

      case NSXMLProcessingInstructionKind:
	[string appendFormat: @"<?%@", [self name]];
	if ([value length] > 0)
	  {
	    [string appendFormat: @" %@", value];
	  }
	[string appendString: @"?>"];
	break;

      case NSXMLAttributeKind:
	[string appendFormat: @"%@=%C%@%C", [self name], quote,
	  GSXMLEscapedString(value, quote), quote];
	break;

      case NSXMLNamespaceKind:
	if ([[self name] length] > 0)
	  {
	    [string appendFormat: @"xmlns:%@=%C%@%C", [self name], quote,
	      GSXMLEscapedString(value, quote), quote];
	  }
	else
	  {
	    [string appendFormat: @"xmlns=%C%@%C", quote,
	      GSXMLEscapedString(value, quote), quote];
	  }
	break;

      default:
	break;
    }
}

/* The children of the receiver written as content: each on a line of its
 * own when pretty printing and there is no text among them, else as they
 * are.  Returns whether the children went on lines of their own.
 */
- (BOOL) _appendChildrenToString: (NSMutableString*)string
			 options: (NSUInteger)theOptions
{
  NSArray	*kids = internal->children;
  NSUInteger	count = [kids count];
  NSUInteger	i;
  BOOL		lines = NO;

  if ((theOptions & NSXMLNodePrettyPrint) && count > 0)
    {
      lines = YES;
      for (i = 0; i < count; i++)
	{
	  NSXMLNode	*kid = [kids objectAtIndex: i];

	  if ([kid kind] == NSXMLTextKind)
	    {
	      lines = NO;
	      break;
	    }
	}
    }
  for (i = 0; i < count; i++)
    {
      NSXMLNode	*kid = [kids objectAtIndex: i];

      if (lines)
	{
	  [string appendString: @"\n"];
	  appendIndentation(string, [kid _indentation]);
	}
      [kid _appendXMLToString: string options: theOptions];
    }
  return lines;
}

- (void) _detachChild: (NSXMLNode*)child
{
  NSUInteger	index;

  if (internal->children == nil)
    {
      return;
    }
  index = [internal->children indexOfObjectIdenticalTo: child];
  if (index != NSNotFound)
    {
      [self _removeChildAtIndex: index];
    }
}

- (NSUInteger) _indentation
{
  NSUInteger	level = [self level];

  return (level > 1) ? 4 * (level - 1) : 0;
}

- (void) _insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  NSXMLNode	*ancestor;

  if (child == nil)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"[%@-%@] nil child",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
    }
  if ([child parent] != nil)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[%@-%@] the child already has a parent",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
    }
  if (index > [internal->children count])
    {
      [NSException raise: NSRangeException
		  format: @"[%@-%@] index %"PRIuPTR" out of range",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd), index];
    }
  if (NO == [self _acceptsChild: child])
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"[%@-%@] may not hold a child of kind %"PRIuPTR,
	NSStringFromClass([self class]), NSStringFromSelector(_cmd),
	[child kind]];
    }
  for (ancestor = self; ancestor != nil; ancestor = [ancestor parent])
    {
      if (ancestor == child)
	{
	  [NSException raise: NSInvalidArgumentException
		      format: @"[%@-%@] a node may not hold its ancestor",
	    NSStringFromClass([self class]), NSStringFromSelector(_cmd)];
	}
    }
  if (internal->children == nil)
    {
      internal->children = [NSMutableArray new];
    }
  [internal->children insertObject: child atIndex: index];
  [child _setParent: self];
}

- (void) _removeChildAtIndex: (NSUInteger)index
{
  NSXMLNode	*child;

  if (index >= [internal->children count])
    {
      [NSException raise: NSRangeException
		  format: @"[%@-%@] index %"PRIuPTR" out of range",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd), index];
    }
  child = [internal->children objectAtIndex: index];
  AUTORELEASE(RETAIN(child));
  [child _setParent: nil];
  [internal->children removeObjectAtIndex: index];
  if ([internal->children count] == 0)
    {
      DESTROY(internal->children);
    }
}

- (void) _setChildren: (NSArray*)nodes
{
  NSUInteger	count = [internal->children count];
  NSUInteger	i;

  while (count-- > 0)
    {
      [self _removeChildAtIndex: count];
    }
  for (i = 0; i < [nodes count]; i++)
    {
      [self _insertChild: [nodes objectAtIndex: i] atIndex: i];
    }
}

- (NSUInteger) _options
{
  return internal->options;
}

- (void) _setOptions: (NSUInteger)theOptions
{
  internal->options = theOptions;
}

- (void) _setParent: (NSXMLNode*)aNode
{
  internal->parent = aNode;
}

- (NSString*) _XPathStep
{
  NSXMLNode	*p = [self parent];
  NSUInteger	position = 1;
  NSUInteger	i;
  NSArray	*siblings;

  switch (internal->kind)
    {
      case NSXMLAttributeKind:
	return [NSString stringWithFormat: @"@%@", [self name]];
      case NSXMLNamespaceKind:
	return [NSString stringWithFormat: @"namespace::%@", [self name]];
      case NSXMLElementKind:
	if (p == nil)
	  {
	    return [self name];
	  }
	siblings = [p children];
	for (i = 0; i < [siblings count]; i++)
	  {
	    NSXMLNode	*s = [siblings objectAtIndex: i];

	    if (s == self)
	      {
		break;
	      }
	    if ([s kind] == NSXMLElementKind
	      && [[s name] isEqualToString: [self name]])
	      {
		position++;
	      }
	  }
	return [NSString stringWithFormat: @"%@[%"PRIuPTR"]",
	  [self name], position];
      default:
	if (p == nil)
	  {
	    return @"";
	  }
	return [NSString stringWithFormat: @"node()[%"PRIuPTR"]",
	  [self index] + 1];
    }
}

@end

@implementation NSXMLNode

+ (void) initialize
{
  if (self == [NSXMLNode class])
    {
      NSUInteger	i;

      for (i = 0; i < 5; i++)
	{
	  NSXMLNode	*n;

	  n = [[NSXMLNode alloc] initWithKind: NSXMLNamespaceKind];
	  [n setName: predefinedPrefixes[i]];
	  [n setStringValue: predefinedURIs[i]];
	  predefinedNamespaces[i] = n;
	}
    }
}

+ (id) attributeWithName: (NSString*)name
	     stringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLAttributeKind];
  [n setName: name];
  [n setStringValue: stringValue];
  return AUTORELEASE(n);
}

+ (id) attributeWithName: (NSString*)name
		     URI: (NSString*)URI
	     stringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLAttributeKind];
  [n setName: name];
  [n setURI: URI];
  [n setStringValue: stringValue];
  return AUTORELEASE(n);
}

+ (id) commentWithStringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLCommentKind];
  [n setStringValue: stringValue];
  return AUTORELEASE(n);
}

+ (id) DTDNodeWithXMLString: (NSString*)string
{
  NSXMLNode *n;

  n = [[NSXMLDTDNode alloc] initWithXMLString: string];
  return AUTORELEASE(n);
}

+ (id) document
{
  NSXMLNode *n;

  n = [[NSXMLDocument alloc] initWithKind: NSXMLDocumentKind];
  return AUTORELEASE(n);
}

+ (id) documentWithRootElement: (NSXMLElement*)element
{
  NSXMLDocument	*d;

  d = [[NSXMLDocument alloc] initWithRootElement: element];
  return AUTORELEASE(d);
}

+ (id) elementWithName: (NSString*)name
{
  NSXMLNode *n;

  n = [[NSXMLElement alloc] initWithName: name];
  return AUTORELEASE(n);
}

+ (id) elementWithName: (NSString*)name
	      children: (NSArray*)children
	    attributes: (NSArray*)attributes
{
  NSXMLElement *e = [self elementWithName: name];

  [e insertChildren: children atIndex: 0];
  [e setAttributes: attributes];
  return e;
}

+ (id) elementWithName: (NSString*)name
		   URI: (NSString*)URI
{
  NSXMLNode *n;

  n = [[NSXMLElement alloc] initWithName: name URI: URI];
  return AUTORELEASE(n);
}

+ (id) elementWithName: (NSString*)name
	   stringValue: (NSString*)string
{
  NSXMLElement *e;

  e = [[NSXMLElement alloc] initWithName: name stringValue: string];
  return AUTORELEASE(e);
}

+ (NSString*) localNameForName: (NSString*)name
{
  NSRange	r = [name rangeOfString: @":"];

  if (r.length == 0)
    {
      return name;
    }
  return [name substringFromIndex: NSMaxRange(r)];
}

+ (id) namespaceWithName: (NSString*)name
	     stringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLNamespaceKind];
  [n setName: name];
  [n setStringValue: stringValue];
  return AUTORELEASE(n);
}

+ (NSXMLNode*) predefinedNamespaceForPrefix: (NSString*)name
{
  NSUInteger	i;

  for (i = 0; i < 5; i++)
    {
      if ([name isEqualToString: predefinedPrefixes[i]])
	{
	  return predefinedNamespaces[i];
	}
    }
  return nil;
}

+ (NSString*) prefixForName: (NSString*)name
{
  NSRange	r = [name rangeOfString: @":"];

  if (r.length == 0)
    {
      return @"";
    }
  return [name substringToIndex: r.location];
}

+ (id) processingInstructionWithName: (NSString*)name
			 stringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLProcessingInstructionKind];
  [n setName: name];
  [n setStringValue: stringValue];
  return AUTORELEASE(n);
}

+ (id) textWithStringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLTextKind];
  [n setStringValue: stringValue];
  return AUTORELEASE(n);
}

- (NSString*) canonicalXMLStringPreservingComments: (BOOL)comments
{
  NSString	*s;

  s = [GSXMLLibxml canonicalXMLStringForNode: self comments: comments];
  if (s == nil)
    {
      s = [self XMLStringWithOptions: NSXMLNodePreserveWhitespace];
    }
  return s;
}

- (NSXMLNode*) childAtIndex: (NSUInteger)index
{
  if (index >= [internal->children count])
    {
      [NSException raise: NSRangeException
		  format: @"[%@-%@] index %"PRIuPTR" out of range",
	NSStringFromClass([self class]), NSStringFromSelector(_cmd), index];
    }
  return [internal->children objectAtIndex: index];
}

- (NSUInteger) childCount
{
  return [internal->children count];
}

- (NSArray*) children
{
  if ([internal->children count] == 0)
    {
      return nil;
    }
  return AUTORELEASE([internal->children copy]);
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLNode);
}

- (id) copyWithZone: (NSZone*)zone
{
  NSXMLNode	*c;
  NSUInteger	count = [internal->children count];
  NSUInteger	i;

  c = [[[self class] allocWithZone: zone] initWithKind: internal->kind
					       options: internal->options];
  ASSIGNCOPY(GSIVar(c, name), internal->name);
  ASSIGNCOPY(GSIVar(c, URI), internal->URI);
  ASSIGN(GSIVar(c, objectValue), internal->objectValue);
  for (i = 0; i < count; i++)
    {
      NSXMLNode	*child = [[internal->children objectAtIndex: i] copyWithZone: zone];

      [c _insertChild: child atIndex: i];
      RELEASE(child);
    }
  return c;
}

- (NSString*) description
{
  return [self XMLString];
}

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
      NSEnumerator	*e = [internal->children objectEnumerator];
      NSXMLNode		*child;

      while ((child = [e nextObject]) != nil)
	{
	  [child _setParent: nil];
	}
      RELEASE(internal->children);
      RELEASE(internal->name);
      RELEASE(internal->URI);
      RELEASE(internal->objectValue);
      GS_DESTROY_INTERNAL(NSXMLNode);
    }
  DEALLOC
}

- (void) detach
{
  [[self parent] _detachChild: self];
}

- (NSUInteger) hash
{
  return [[self name] hash];
}

- (NSUInteger) index
{
  NSXMLNode	*p = [self parent];
  NSArray	*siblings;
  NSUInteger	index;

  if (p == nil)
    {
      return 0;
    }
  switch (internal->kind)
    {
      case NSXMLAttributeKind:
	siblings = [(NSXMLElement*)p attributes];
	break;
      case NSXMLNamespaceKind:
	siblings = [(NSXMLElement*)p namespaces];
	break;
      default:
	siblings = [p children];
	break;
    }
  if (siblings == nil)
    {
      return 0;
    }
  index = [siblings indexOfObjectIdenticalTo: self];
  return (index == NSNotFound) ? 0 : index;
}

- (id) init
{
  return [self initWithKind: NSXMLInvalidKind];
}

- (id) initWithKind: (NSXMLNodeKind)theKind
{
  return [self initWithKind: theKind options: 0];
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  Class theSubclass = [NSXMLNode class];

  /*
   * We find the correct subclass for specific node kinds:
   */
  switch (theKind)
    {
      case NSXMLDocumentKind:
	theSubclass = [NSXMLDocument class];
	break;

      case NSXMLElementKind:
	theSubclass = [NSXMLElement class];
	break;

      case NSXMLDTDKind:
	theSubclass = [NSXMLDTD class];
	break;

      case NSXMLElementDeclarationKind:
      case NSXMLEntityDeclarationKind:
      case NSXMLNotationDeclarationKind:
	theSubclass = [NSXMLDTDNode class];
	break;

      case NSXMLAttributeDeclarationKind:
	if (NO == [self isKindOfClass: [NSXMLDTDNode class]])
	  {
	    RELEASE(self);
	    return nil;
	  }
	theSubclass = [NSXMLDTDNode class];
	break;

      case NSXMLInvalidKind:
      case NSXMLNamespaceKind:
      case NSXMLAttributeKind:
      case NSXMLCommentKind:
      case NSXMLProcessingInstructionKind:
      case NSXMLTextKind:
	break;

      default:
	theKind = NSXMLInvalidKind;
	break;
    }

  /*
   * Check whether we are already initializing an instance of the given
   * subclass. If we are not, release ourselves and allocate a subclass
   * instance instead.
   */
  if (NO == [self isKindOfClass: theSubclass])
    {
      RELEASE(self);
      return [[theSubclass alloc] initWithKind: theKind
				       options: theOptions];
    }

  if ((self = [super init]) != nil)
    {
      [self _createInternal];
      internal->kind = theKind;
      internal->options = theOptions;
    }
  return self;
}

- (BOOL) isEqual: (id)other
{
  NSUInteger	count;
  NSUInteger	i;

  if (other == self)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [NSXMLNode class]]
    || [self kind] != [other kind])
    {
      return NO;
    }
  if (NO == [[self name] isEqual: [other name]]
    && ([self name] != nil || [other name] != nil))
    {
      return NO;
    }
  if (NO == [[self URI] isEqual: [other URI]]
    && ([self URI] != nil || [other URI] != nil))
    {
      return NO;
    }
  count = [self childCount];
  if (count != [other childCount])
    {
      return NO;
    }
  if (count == 0)
    {
      return [[self stringValue] isEqualToString: [other stringValue]];
    }
  for (i = 0; i < count; i++)
    {
      if (NO == [[self childAtIndex: i] isEqual: [other childAtIndex: i]])
	{
	  return NO;
	}
    }
  return YES;
}

- (NSXMLNodeKind) kind
{
  return internal->kind;
}

- (NSUInteger) level
{
  NSXMLNode	*p = [self parent];
  NSUInteger	level = 0;

  while (p != nil)
    {
      level++;
      p = [p parent];
    }
  return level;
}

- (NSString*) localName
{
  switch (internal->kind)
    {
      case NSXMLElementKind:
      case NSXMLAttributeKind:
	return [[self class] localNameForName: internal->name];
      case NSXMLInvalidKind:
	return nil;
      default:
	return [self name];
    }
}

- (NSString*) name
{
  switch (internal->kind)
    {
      case NSXMLInvalidKind:
      case NSXMLTextKind:
      case NSXMLCommentKind:
      case NSXMLDocumentKind:
	return nil;
      case NSXMLNamespaceKind:
	return (internal->name == nil) ? @"" : internal->name;
      default:
	return internal->name;
    }
}

- (NSXMLNode*) _nodeFollowingInNaturalDirection: (BOOL)forward
{
  NSXMLNode *ancestor = self;
  NSXMLNode *candidate = nil;
  NSXMLNodeKind theKind;

  if (forward)
    {
      /* Node walking is a depth-first thingy. Hence, we consider children first: */
      if (0 != [self childCount])
        {
          candidate = [self childAtIndex: 0];
        }
    }

  /* If there are no children, we move on to siblings: */
  /* If there are no siblings left for the receiver, we recurse down to the root
   * of the tree until we find an ancestor with further siblings: */
  while ((nil == candidate) && (nil != ancestor))
    {
      if (forward)
	{
	  candidate = [ancestor nextSibling];
	}
      else
	{
	  candidate = [ancestor previousSibling];
	}
      ancestor = [ancestor parent];
    }

  /* No children, no next siblings, no next siblings for any ancestor: We are
   * the last node */
  if (nil == candidate)
    {
      return nil;
    }

  if (!forward)
    {
      /* Node walking is a depth-first thingy. Hence, we consider children first: */
      while (0 != [candidate childCount])
        {
          candidate = [candidate childAtIndex: [candidate childCount] - 1];
        }
    }

  /* Sanity check: Namespace and attribute nodes are skipped: */
  theKind = [candidate kind];
  if ((NSXMLAttributeKind == theKind) || (NSXMLNamespaceKind == theKind))
    {
      return [candidate _nodeFollowingInNaturalDirection: forward];
    }
  return candidate;
}

- (NSXMLNode*) nextNode
{
  return [self _nodeFollowingInNaturalDirection: YES];
}

- (NSXMLNode*) nextSibling
{
  NSXMLNode	*p = [self parent];
  NSArray	*siblings = [p children];
  NSUInteger	index;

  if (siblings == nil)
    {
      return nil;
    }
  index = [siblings indexOfObjectIdenticalTo: self];
  if (index == NSNotFound || index + 1 >= [siblings count])
    {
      return nil;
    }
  return [siblings objectAtIndex: index + 1];
}

- (id) objectValue
{
  return internal->objectValue;
}

- (NSXMLNode*) parent
{
  return internal->parent;
}

- (NSString*) prefix
{
  switch (internal->kind)
    {
      case NSXMLElementKind:
      case NSXMLAttributeKind:
	return [[self class] prefixForName: internal->name];
      case NSXMLInvalidKind:
	return nil;
      default:
	return @"";
    }
}

- (NSXMLNode*) previousNode
{
  return [self _nodeFollowingInNaturalDirection: NO];
}

- (NSXMLNode*) previousSibling
{
  NSXMLNode	*p = [self parent];
  NSArray	*siblings = [p children];
  NSUInteger	index;

  if (siblings == nil)
    {
      return nil;
    }
  index = [siblings indexOfObjectIdenticalTo: self];
  if (index == NSNotFound || index == 0)
    {
      return nil;
    }
  return [siblings objectAtIndex: index - 1];
}

- (NSXMLDocument*) rootDocument
{
  NSXMLNode	*top = self;

  while ([top parent] != nil)
    {
      top = [top parent];
    }
  if ([top kind] == NSXMLDocumentKind)
    {
      return (NSXMLDocument*)top;
    }
  return nil;
}

- (NSString*) stringValue
{
  return stringForObjectValue(internal->objectValue);
}

- (void) setObjectValue: (id)value
{
  ASSIGN(internal->objectValue, value);
}

- (void) setName: (NSString *)name
{
  switch (internal->kind)
    {
      case NSXMLInvalidKind:
      case NSXMLTextKind:
      case NSXMLCommentKind:
      case NSXMLDocumentKind:
	return;
      default:
	ASSIGNCOPY(internal->name, name);
    }
}

- (void) setStringValue: (NSString*)string
{
  [self setStringValue: string resolvingEntities: NO];
}

- (void) setStringValue: (NSString*)string resolvingEntities: (BOOL)resolve
{
  if (resolve)
    {
      string = stringResolvingEntities(string);
    }
  [self setObjectValue: AUTORELEASE([string copy])];
}

- (void) setURI: (NSString*)URI
{
  switch (internal->kind)
    {
      case NSXMLElementKind:
      case NSXMLAttributeKind:
	ASSIGNCOPY(internal->URI, (URI == nil) ? @"" : URI);
	break;
      case NSXMLDocumentKind:
	ASSIGNCOPY(internal->URI, URI);
	break;
      default:
	break;
    }
}

- (NSString*) URI
{
  switch (internal->kind)
    {
      case NSXMLAttributeKind:
	if (internal->URI == nil)
	  {
	    NSString	*prefix = [self prefix];
	    NSXMLNode	*p = [self parent];

	    if ([prefix length] > 0 && [p kind] == NSXMLElementKind)
	      {
		return [(NSXMLElement*)p _URIForPrefix: prefix];
	      }
	  }
	return ([internal->URI length] == 0) ? nil : internal->URI;
      case NSXMLDocumentKind:
	return internal->URI;
      default:
	return nil;
    }
}

- (NSString*) XMLString
{
  return [self XMLStringWithOptions: NSXMLNodeOptionsNone];
}

- (NSString*) XMLStringWithOptions: (NSUInteger)theOptions
{
  NSMutableString	*string = [NSMutableString string];

  [self _appendXMLToString: string options: theOptions];
  return string;
}

- (NSString*) XPath
{
  NSMutableArray	*steps = [NSMutableArray array];
  NSXMLNode		*node = self;
  NSXMLNode		*top = self;

  if ([self kind] == NSXMLDocumentKind)
    {
      return @"";
    }
  while ([top parent] != nil)
    {
      top = [top parent];
    }
  if ([top kind] == NSXMLDocumentKind)
    {
      while (node != top)
	{
	  [steps insertObject: [node _XPathStep] atIndex: 0];
	  node = [node parent];
	}
      return [@"/" stringByAppendingString:
	[steps componentsJoinedByString: @"/"]];
    }
  while (node != nil)
    {
      [steps insertObject: [node _XPathStep] atIndex: 0];
      node = [node parent];
    }
  return [steps componentsJoinedByString: @"/"];
}

- (NSArray*) nodesForXPath: (NSString*)anxpath error: (NSError**)error
{
  if (error != NULL)
    {
      *error = nil;
    }
  return [GSXMLLibxml objectsForXPath: anxpath
			      context: self
			    constants: nil
			    nodesOnly: YES
				error: error];
}

- (NSArray*) objectsForXQuery: (NSString*)xquery
		    constants: (NSDictionary*)constants
			error: (NSError**)error
{
  if (error != NULL)
    {
      *error = nil;
    }
  return [GSXMLLibxml objectsForXPath: xquery
			      context: self
			    constants: constants
			    nodesOnly: NO
				error: error];
}

- (NSArray*) objectsForXQuery: (NSString*)xquery error: (NSError**)error
{
  return [self objectsForXQuery: xquery
		      constants: nil
			  error: error];
}

@end
