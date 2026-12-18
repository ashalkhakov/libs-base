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

#if defined(HAVE_LIBXML)

#define GSInternal	NSXMLNodeInternal

#import "Foundation/NSCharacterSet.h"
#import "Foundation/NSCalendarDate.h"
#import "Foundation/NSTimeZone.h"
#import "Foundation/NSValue.h"
#import "Foundation/NSError.h"
#import "NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLNode)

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
	timeZone: [NSTimeZone timeZoneForSecondsFromGMT: 0] locale: nil];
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

static void
appendContent(xmlNodePtr node, NSMutableString *s)
{
  xmlNodePtr	child;

  for (child = node->children; child != NULL; child = child->next)
    {
      switch (child->type)
	{
	  case XML_ELEMENT_NODE:
	    appendContent(child, s);
	    break;
	  case XML_ENTITY_REF_NODE:
	    {
	      xmlChar	*content = xmlNodeGetContent(child);

	      if (content != NULL)
		{
		  [s appendString: StringFromXMLStringPtr(content)];
		  xmlFree(content);
		}
	    }
	    break;
	  case XML_TEXT_NODE:
	  case XML_CDATA_SECTION_NODE:
	  case XML_COMMENT_NODE:
	  case XML_PI_NODE:
	    if (child->content != NULL)
	      {
		[s appendString: StringFromXMLStringPtr(child->content)];
	      }
	    break;
	  default:
	    break;
	}
    }
}

BOOL
GSXMLNodeHasURI(xmlNodePtr node)
{
  NSXMLNode	*o = (node == NULL) ? nil : (NSXMLNode*)node->_private;

  return (o != nil && GSIVar(o, hasURI)) ? YES : NO;
}

void
GSXMLSetNodeHasURI(xmlNodePtr node)
{
  GSIVar([NSXMLNode _objectForNode: node], hasURI) = YES;
}

void
GSXMLSetDetachedDocument(xmlNodePtr top, xmlDocPtr doc)
{
  if (top->_private != NULL)
    {
      GSIVar((NSXMLNode*)top->_private, detached) = doc;
    }
}

xmlDocPtr
GSXMLNewOutputDocument(void)
{
  xmlDocPtr	doc = xmlNewDoc((const xmlChar *)"1.0");

  doc->encoding = xmlStrdup((const xmlChar *)"UTF-8");
  return doc;
}

static void
outputAppend(xmlNodePtr parent, xmlNodePtr child)
{
  child->parent = parent;
  if (parent->last != NULL)
    {
      parent->last->next = child;
      child->prev = parent->last;
    }
  else
    {
      parent->children = child;
    }
  parent->last = child;
}

static xmlNodePtr
outputLineBreak(xmlDocPtr doc, NSUInteger level)
{
  NSUInteger	spaces = (level > 1) ? 4 * (level - 1) : 0;
  NSString	*s;

  s = [@"\n" stringByPaddingToLength: spaces + 1
			  withString: @" "
		     startingAtIndex: 0];
  return xmlNewDocText(doc, XMLSTRING(s));
}

static BOOL
outputIsText(NSXMLNode *node)
{
  return ([node kind] == NSXMLTextKind) ? YES : NO;
}

static void
outputChildren(NSXMLNode *element, xmlDocPtr doc, xmlNodePtr x,
  NSUInteger options)
{
  NSArray	*children = [element children];
  NSUInteger	count = [children count];
  BOOL		pretty = (options & NSXMLNodePrettyPrint) ? YES : NO;
  NSUInteger	i;

  for (i = 0; i < count; i++)
    {
      NSXMLNode	*n = [children objectAtIndex: i];

      if (pretty
	&& NO == outputIsText((i == 0) ? n : [children objectAtIndex: i - 1]))
	{
	  outputAppend(x, outputLineBreak(doc, [n level]));
	}
      GSXMLOutputNode(n, doc, x, options);
    }
  if (pretty && count > 0 && NO == outputIsText([children lastObject]))
    {
      outputAppend(x, outputLineBreak(doc, [element level]));
    }
}

void
GSXMLOutputNode(NSXMLNode *node, xmlDocPtr doc, xmlNodePtr parent,
  NSUInteger options)
{
  xmlNodePtr	source = [node _node];
  NSString	*value;
  xmlNodePtr	x = NULL;

  switch ([node kind])
    {
      case NSXMLElementKind:
	{
	  NSEnumerator	*e;
	  NSXMLNode	*n;

	  x = xmlNewDocNode(doc, NULL, XMLSTRING([node name]), NULL);
	  outputAppend(parent, x);
	  e = [[(NSXMLElement*)node namespaces] objectEnumerator];
	  while ((n = [e nextObject]) != nil)
	    {
	      NSString	*prefix = [n name];

	      xmlNewNs(x, XMLSTRING([n stringValue]),
		([prefix length] > 0) ? XMLSTRING(prefix) : NULL);
	    }
	  e = [[(NSXMLElement*)node attributes] objectEnumerator];
	  while ((n = [e nextObject]) != nil)
	    {
	      xmlNewProp(x, XMLSTRING([n name]), XMLSTRING([n stringValue]));
	    }
	  outputChildren(node, doc, x, options);
	  if (x->children == NULL
	    && ((options & NSXMLNodeExpandEmptyElement)
	      || 0 == ((options | GSIVar(node, options))
		& NSXMLNodeCompactEmptyElement)))
	    {
	      outputAppend(x, xmlNewDocText(doc, (const xmlChar *)""));
	    }
	}
	break;

      case NSXMLTextKind:
	value = [node stringValue];
	if (source != NULL && source->type == XML_CDATA_SECTION_NODE)
	  {
	    const char	*s = [value UTF8String];

	    x = xmlNewCDataBlock(doc, (const xmlChar *)s, (int)strlen(s));
	  }
	else
	  {
	    x = xmlNewDocText(doc, XMLSTRING(value));
	  }
	outputAppend(parent, x);
	break;

      case NSXMLCommentKind:
	x = xmlNewDocComment(doc, XMLSTRING([node stringValue]));
	outputAppend(parent, x);
	break;

      case NSXMLProcessingInstructionKind:
	value = [node stringValue];
	x = xmlNewDocPI(doc, XMLSTRING([node name]),
	  ([value length] > 0) ? XMLSTRING(value) : NULL);
	outputAppend(parent, x);
	break;

      default:
	break;
    }
}

NSData *
GSXMLSavedNode(xmlNodePtr node, const char *encoding)
{
  xmlBufferPtr		buffer = xmlBufferCreate();
  xmlSaveCtxtPtr	ctxt;
  int			saveOptions = XML_SAVE_NO_DECL;
  NSData		*result = nil;

  if (buffer == NULL)
    {
      return nil;
    }
#if LIBXML_VERSION >= 20702
  saveOptions |= XML_SAVE_AS_XML;
#endif
  ctxt = xmlSaveToBuffer(buffer, encoding, saveOptions);
  if (ctxt != NULL)
    {
      xmlSaveTree(ctxt, node);
      if (xmlSaveClose(ctxt) >= 0)
	{
	  result = [NSData dataWithBytes: xmlBufferContent(buffer)
				  length: xmlBufferLength(buffer)];
	}
    }
  xmlBufferFree(buffer);
  return result;
}


/* FIXME ... the libxml2 data structure representing a namespace has a
 * completely different layout from that of almost all other nodes, so
 * the generic xmlNode code won't work and we need to check the type
 * in every method we use!
 */
@implementation NSXMLNode (Private)
- (void *) _node
{
  return internal->node.node;
}

- (void) _setNode: (void *)_anode
{
  DESTROY(internal->subNodes);
  internal->node.node = _anode;
  if (internal->node.node != NULL)
    {
      if (internal->node.node->type == XML_NAMESPACE_DECL)
        {
          ((xmlNsPtr)(internal->node.node))->_private = self;
        }
      else
        {
          internal->node.node->_private = self;
        }
    }
}

+ (NSXMLNode *) _objectForNode: (xmlNodePtr)node
{
  NSXMLNode *result = nil;
  
  if (node)
    {
      if (node->type == XML_NAMESPACE_DECL)
        {
          result = ((xmlNs *)node)->_private;
        }
      else
        {
          result = node->_private;
        }
      if (result == nil)
	{
          Class cls;
          NSXMLNodeKind kind;
          xmlElementType type = node->type;
          xmlDoc *docNode;
          NSXMLDocument *doc = nil;
          
	  switch (type)
	    {
	      case XML_DOCUMENT_NODE:
              case XML_HTML_DOCUMENT_NODE:
		cls = [NSXMLDocument class];
		kind = NSXMLDocumentKind;
		break;
	      case XML_ELEMENT_NODE: 
		cls = [NSXMLElement class];
		kind = NSXMLElementKind;
		break;
	      case XML_DTD_NODE:
		cls = [NSXMLDTD class];
		kind = NSXMLDTDKind;
		break;
	      case XML_ATTRIBUTE_DECL: 
		cls = [NSXMLDTDNode class];
		kind = NSXMLAttributeDeclarationKind;
		break;
	      case XML_ELEMENT_DECL: 
		cls = [NSXMLDTDNode class];
		kind = NSXMLElementDeclarationKind;
		break;
	      case XML_ENTITY_DECL: 
		cls = [NSXMLDTDNode class];
		kind = NSXMLEntityDeclarationKind;
		break;
	      case XML_NOTATION_NODE: 
		cls = [NSXMLDTDNode class];
		kind = NSXMLNotationDeclarationKind;
		break;
	      case XML_ATTRIBUTE_NODE: 
		cls = [NSXMLNode class];
		kind = NSXMLAttributeKind;
		break;
	      case XML_CDATA_SECTION_NODE:
		cls = [NSXMLNode class];
		kind = NSXMLTextKind;
		break;
	      case XML_COMMENT_NODE: 
		cls = [NSXMLNode class];
		kind = NSXMLCommentKind;
		break;
	      case XML_NAMESPACE_DECL: 
		cls = [NSXMLNode class];
		kind = NSXMLNamespaceKind;
		break;
	      case XML_PI_NODE: 
		cls = [NSXMLNode class];
		kind = NSXMLProcessingInstructionKind;
		break;
	      case XML_TEXT_NODE: 
		cls = [NSXMLNode class];
		kind = NSXMLTextKind;
		break;
	      default: 
		NSLog(@"ERROR: _objectForNode: called with a node of type %d",
		  type);
		return nil;
		break;
	    }
          if (node->type == XML_NAMESPACE_DECL)
            {
              docNode = NULL;
            }
          else
            {
              docNode = node->doc;
            }

          if ((docNode != NULL) && ((xmlNodePtr)docNode != node)
	    && (NULL != docNode->children))
            {
              doc = (NSXMLDocument*)[self _objectForNode: (xmlNodePtr)docNode];
              if (doc != nil)
                {
                  cls = [[doc class] replacementClassForClass: cls];
                }
            }

          result = [[cls alloc] _initWithNode: node kind: kind];
	  AUTORELEASE(result);
	  if (type == XML_CDATA_SECTION_NODE)
	    {
	      GSIVar(result, options) |= NSXMLNodeIsCDATA;
	    }
          if (node->type == XML_NAMESPACE_DECL)
            {
              [doc _addSubNode: result];
            }
          else
            {
              if (node->parent && NO == GSXMLIsHolderDTD(node->parent))
                {
                  NSXMLNode *parent = [self _objectForNode: node->parent];
                  [parent _addSubNode: result];
                }
            }
	}
    }
  
  return result;
}

- (void) _addSubNode: (NSXMLNode *)subNode
{
  if (!internal->subNodes)
    internal->subNodes = [[NSMutableArray alloc] init];
  if ([internal->subNodes indexOfObjectIdenticalTo: subNode] == NSNotFound)
    {
      [internal->subNodes addObject: subNode];
    }
}

- (void) _removeSubNode: (NSXMLNode *)subNode
{
  // retain temporarily so we can safely remove from our subNodes list first
  AUTORELEASE(RETAIN(subNode));
  [internal->subNodes removeObjectIdenticalTo: subNode];
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLNode);
}

- (id) _initWithNode: (xmlNodePtr)theNode kind: (NSXMLNodeKind)theKind
{
  if ((self = [super init]))
    {
      [self _createInternal];
      [self _setNode: theNode];
      internal->kind = theKind;
    }
  return self;
}

- (xmlNodePtr) _childNodeAtIndex: (NSUInteger)index
{
  NSUInteger count = 0;
  xmlNodePtr theNode = internal->node.node;
  xmlNodePtr children;

  if ((theNode->type == XML_NAMESPACE_DECL)
    || (theNode->type == XML_ATTRIBUTE_NODE))
    {
      return NULL;
    }

  children = theNode->children;
  while (children != NULL && children->type == XML_DTD_NODE)
    {
      children = children->next;
    }
  if (!children)
    return NULL; // the Cocoa docs say it returns nil if there are no children

  while (children != NULL && count++ < index)
    {
      children = children->next;
      while (children != NULL && children->type == XML_DTD_NODE)
        {
          children = children->next;
        }
    }

  if (count < index)
    [NSException raise: NSRangeException format: @"child index too large"];

  return children;
}

- (void) _insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  xmlNodePtr	childNode = (xmlNodePtr)[child _node];
  xmlNodePtr	added;

  added = GSXMLInsertChild(internal->node.node, childNode,
    [self _childNodeAtIndex: index], &GSIVar(child, detached));
  if (added != childNode)
    {
      if (added != NULL)
        {
          [child _invalidate];
        }
      return;
    }
  [self _addSubNode: child];
}

- (NSString*) _XMLStringWithLibxmlOptions: (NSUInteger)theOptions
{
  NSString     *string = nil;
  xmlBufferPtr buffer;
  int error = 0;
  int xmlOptions = 0;

  buffer = xmlBufferCreate();
  if (buffer == NULL)
    {
      // FIXME: xmlGetLastError()
      return nil;
    }

  // XML_SAVE_XHTML XML_SAVE_AS_HTML XML_SAVE_NO_DECL XML_SAVE_NO_XHTML
#if LIBXML_VERSION >= 20702
  xmlOptions |= XML_SAVE_AS_XML;
#endif
#if LIBXML_VERSION >= 20708
  if (theOptions & NSXMLNodePreserveWhitespace)
    {
      xmlOptions |= XML_SAVE_WSNONSIG;
    }
#endif
#if LIBXML_VERSION >= 20622
  //NSXMLNodeExpandEmptyElement is the default
  if ((theOptions & NSXMLNodeCompactEmptyElement) == 0)
    {
      xmlOptions |= XML_SAVE_NO_EMPTY;
    }
#endif
#if LIBXML_VERSION >= 20617
  if (theOptions & NSXMLNodePrettyPrint)
    {
      xmlOptions |= XML_SAVE_FORMAT;
    }
#endif
  
#if LIBXML_VERSION >= 20623
  {
    xmlSaveCtxtPtr ctxt;

    ctxt = xmlSaveToBuffer(buffer, "utf-8", xmlOptions);
    xmlSaveTree(ctxt, internal->node.node);
    error = xmlSaveClose(ctxt);
  }
#else
  {
    xmlDocPtr doc = NULL;

    if (internal->node.node->type != XML_NAMESPACE_DECL)
      {
        doc = internal->node.node->doc;
      }
    error = xmlNodeDump(buffer, doc, internal->node.node, 1, 1);
  }
#endif
  if (-1 == error)
    {
      xmlBufferFree(buffer);
      return nil;
    }

#if LIBXML_VERSION >= 21300
  string
    = StringFromXMLString(xmlBufferContent(buffer), xmlBufferLength(buffer));
#else
  string = StringFromXMLString(buffer->content, buffer->use);
#endif
  xmlBufferFree(buffer);

  if ([self kind] == NSXMLTextKind)
    {
      return string;
    }
  else
    {
      return [string stringByTrimmingCharactersInSet: 
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
}

- (void) _setNamespaceParent: (NSXMLNode*)element
{
  internal->nsParent = element;
}

- (BOOL) _moveToDTD: (xmlDtdPtr)dtd before: (xmlNodePtr)before
{
  xmlNodePtr	old = internal->node.node;
  xmlDocPtr	holder = NULL;
  xmlNodePtr	n;

  if (dtd == NULL)
    {
      holder = GSXMLNewHolder(NULL, NULL, NULL);
      dtd = holder->intSubset;
    }
  n = GSXMLAddDeclaration(old, dtd, before);
  if (n == NULL)
    {
      if (holder != NULL)
	{
	  GSXMLFreeDocument(holder);
	}
      return NO;
    }
  old->_private = NULL;
  if (internal->detached != NULL && old->doc == internal->detached)
    {
      if (old->parent == NULL)
	{
	  xmlFreeNode(old);
	}
      GSXMLFreeDocument(internal->detached);
    }
  else
    {
      GSXMLRemoveDeclaration(old);
    }
  internal->detached = holder;
  [self _setNode: n];
  return YES;
}

- (void) _moveDTDToDocument: (xmlDocPtr)doc
{
  xmlDtdPtr		old = internal->node.dtd;
  xmlDocPtr		holder = NULL;
  xmlDtdPtr		dtd;
  xmlNodePtr		cur;
  NSMutableArray	*held;

  if (doc == NULL)
    {
      holder = GSXMLNewHolder(old->name, old->ExternalID, old->SystemID);
      dtd = holder->intSubset;
    }
  else
    {
      dtd = xmlCreateIntSubset(doc, old->name, old->ExternalID,
	old->SystemID);
    }
  for (cur = old->children; cur != NULL; cur = cur->next)
    {
      NSXMLNode	*o = (NSXMLNode*)cur->_private;
      xmlNodePtr n = GSXMLAddDeclaration(cur, dtd, NULL);

      cur->_private = NULL;
      if (o != nil && n != NULL)
	{
	  [o _setNode: n];
	}
    }
  old->_private = NULL;
  if (internal->detached != NULL && old->doc == internal->detached)
    {
      GSXMLFreeDocument(internal->detached);
    }
  else
    {
      GSXMLFreeDTD(old);
    }
  internal->detached = holder;
  held = RETAIN(internal->subNodes);
  [self _setNode: dtd];
  internal->subNodes = held;
}

- (void) _invalidate
{
  internal->kind = NSXMLInvalidKind;
  [self _setNode: NULL];
}

@end


static void
quietXPathError(void *userData, xmlErrorPtr error)
{
}

static NSArray *
execute_xpath(NSXMLNode *context, NSString *xpath_exp, NSDictionary *constants,
              BOOL nodesOnly, NSError **error)
{
  xmlNodePtr		node = [context _node];
  xmlNodePtr		top = node;
  xmlNodePtr		cur;
  xmlDocPtr		doc;
  NSMutableArray	*result = nil;
  xmlXPathContextPtr	xpathCtx;
  xmlXPathObjectPtr	xpathObj;
  xmlNsPtr		ns;

  if (error != NULL)
    {
      *error = nil;
    }
  if (xpath_exp == nil)
    {
      return nil;
    }
  while (top->parent != NULL)
    {
      top = top->parent;
    }
  if (top->doc == NULL)
    {
      [NSXMLNode _objectForNode: top];
      ensure_oldNs(top);
    }
  doc = (top->type == XML_DOCUMENT_NODE) ? (xmlDocPtr)top : top->doc;

  xpathCtx = xmlXPathNewContext(doc);
  if (!xpathCtx) 
    {
      return nil;
    }
  xpathCtx->error = (xmlStructuredErrorFunc)quietXPathError;
  xpathCtx->node = node;

  for (cur = (node->type == XML_ATTRIBUTE_NODE) ? node->parent : node;
    cur != NULL && cur->type == XML_ELEMENT_NODE; cur = cur->parent)
    {
      for (ns = cur->nsDef; ns != NULL; ns = ns->next)
	{
	  if (ns->prefix != NULL && ns->href != NULL
	    && xmlXPathNsLookup(xpathCtx, ns->prefix) == NULL)
	    {
	      xmlXPathRegisterNs(xpathCtx, ns->prefix, ns->href);
	    }
	}
    }
  cur = xmlDocGetRootElement(doc);
  for (ns = (cur == NULL) ? NULL : cur->nsDef; ns != NULL; ns = ns->next)
    {
      if (ns->prefix != NULL && ns->href != NULL
	&& xmlXPathNsLookup(xpathCtx, ns->prefix) == NULL)
	{
	  xmlXPathRegisterNs(xpathCtx, ns->prefix, ns->href);
	}
    }

  if (constants != nil)
    {
      NSEnumerator *keyEnum = [constants keyEnumerator];
      NSString *key;

      while ((key = [keyEnum nextObject]) != nil)
        {
          id			obj = [constants objectForKey: key];
	  xmlXPathObjectPtr	value = NULL;

	  if ([obj isKindOfClass: [NSNumber class]])
	    {
	      value = xmlXPathNewFloat([obj doubleValue]);
	    }
	  else if ([obj isKindOfClass: [NSString class]])
            {
              value = xmlXPathNewString(XMLSTRING(obj));
            }
	  if (value != NULL)
	    {
	      xmlXPathRegisterVariable(xpathCtx, XMLSTRING(key), value);
	    }
        }
    }

  xpathObj = xmlXPathEvalExpression(XMLSTRING(xpath_exp), xpathCtx);
  if (xpathObj == NULL) 
    {
      if (error != NULL)
        {
          NSString	*message;

          message = [NSString stringWithFormat:
	    @"unable to evaluate xpath expression \"%@\" (%d)",
	    xpath_exp, xpathCtx->lastError.code]; 
          *error = [NSError errorWithDomain: @"LibXMLErrorDomain"
	    code: xpathCtx->lastError.code
	    userInfo: [NSDictionary dictionaryWithObject: message
	      forKey: NSLocalizedDescriptionKey]];
        }
      xmlXPathFreeContext(xpathCtx);
      return nil;
    }
  
  switch (xpathObj->type)
    {
      case XPATH_NODESET:
	{
	  xmlNodeSetPtr	nodeset = xpathObj->nodesetval;
	  int		i;

	  result = [NSMutableArray array];
	  for (i = 0; nodeset != NULL && i < nodeset->nodeNr; i++)
	    {
	      id obj = [NSXMLNode _objectForNode: nodeset->nodeTab[i]];

	      if (obj != nil)
		{
		  [result addObject: obj];
		}
	    }
	}
	break;
      case XPATH_BOOLEAN:
	if (!nodesOnly)
	  {
	    result = [NSMutableArray arrayWithObject:
	      [NSNumber numberWithBool: xpathObj->boolval ? YES : NO]];
	  }
	break;
      case XPATH_NUMBER:
	if (!nodesOnly)
	  {
	    result = [NSMutableArray arrayWithObject:
	      [NSNumber numberWithDouble: xpathObj->floatval]];
	  }
	break;
      case XPATH_STRING:
	if (!nodesOnly)
	  {
	    result = [NSMutableArray arrayWithObject:
	      StringFromXMLStringPtr(xpathObj->stringval)];
	  }
	break;
      default:
	break;
    }

  xmlXPathFreeObject(xpathObj);
  xmlXPathFreeContext(xpathCtx); 
  return result;
}

@implementation NSXMLNode

+ (void) initialize
{
  if (self == [NSXMLNode class])
    {
      xmlCheckVersion(LIBXML_VERSION);

      // Protect against libxml2 not being correctly set up on Windows.
      // See: http://www.linuxquestions.org/questions/programming-9/%5Bsolved%5Dusing-libxml2-on-mingw-xmlfree-crashes-839802/
      if (!xmlFree)
        {
          xmlMemGet(&xmlFree, &xmlMalloc, &xmlRealloc, NULL);
        }

      // Switch off default
      xmlKeepBlanksDefault(0);
    }
}

+ (id) attributeWithName: (NSString*)name
	     stringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLAttributeKind];
  [n setStringValue: stringValue];
  [n setName: name];
  
  return AUTORELEASE(n);
}

+ (id) attributeWithName: (NSString*)name
		     URI: (NSString*)URI
	     stringValue: (NSString*)stringValue
{
  NSXMLNode *n;
  
  n = [[self alloc] initWithKind: NSXMLAttributeKind];
  [n setURI: URI];
  [n setStringValue: stringValue];
  [n setName: name];
  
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
  const xmlChar	*xmlName = XMLSTRING(name); 
  xmlChar 	*prefix = NULL;
  xmlChar 	*localName;
  NSString 	*result = name;

  if (NULL == xmlName)
    return nil;

  localName = xmlSplitQName2(xmlName, &prefix);
  if (NULL != localName)
    {
      result = StringFromXMLStringPtr(localName);
      xmlFree(localName);
      xmlFree(prefix);
    }

  return result;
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
  // FIXME: We should cache these instances
  if ([name isEqualToString: @"xml"])
    {
      return [self namespaceWithName: @"xml"
        stringValue: @"http://www.w3.org/XML/1998/namespace"];
    }
  if ([name isEqualToString: @"xs"])
    {
      return [self namespaceWithName: @"xs"
        stringValue: @"http://www.w3.org/2001/XMLSchema"];
    }
  if ([name isEqualToString: @"xsi"])
    {
      return [self namespaceWithName: @"xsi"
        stringValue: @"http://www.w3.org/2001/XMLSchema-instance"];
    }
  if ([name isEqualToString: @"fn"])
    {
      return [self namespaceWithName: @"fn"
        stringValue: @"http://www.w3.org/2003/11/xpath-functions"];
    }
  if ([name isEqualToString: @"local"])
    {
      return [self namespaceWithName: @"local"
        stringValue: @"http://www.w3.org/2003/11/xpath-local-functions"];
    }
  
  return nil;
}

+ (NSString*) prefixForName: (NSString*)name
{
  const xmlChar *xmlName = XMLSTRING(name); 
  xmlChar *localName;
  xmlChar *prefix = NULL;
  NSString *result = @"";

  if (NULL == xmlName)
    {
      return result;
    }

  localName = xmlSplitQName2(xmlName, &prefix);
  if (NULL != prefix)
    {
      result = StringFromXMLStringPtr(prefix);
      xmlFree(localName);
      xmlFree(prefix);
    }

  return result;
}

+ (id) processingInstructionWithName: (NSString*)name
			 stringValue: (NSString*)stringValue
{
  NSXMLNode *n;

  n = [[self alloc] initWithKind: NSXMLProcessingInstructionKind];
  [n setStringValue: stringValue];
  [n setName: name];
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
  NSXMLNodeKind	nodeKind = [self kind];
  xmlDocPtr	out;
  xmlChar	*bytes = NULL;
  int		length;
  NSString	*result = nil;

  if (nodeKind != NSXMLDocumentKind && nodeKind != NSXMLElementKind)
    {
      return nil;
    }
  out = GSXMLNewOutputDocument();
  if (nodeKind == NSXMLDocumentKind)
    {
      NSEnumerator	*e = [[self children] objectEnumerator];
      NSXMLNode		*child;

      while ((child = [e nextObject]) != nil)
	{
	  GSXMLOutputNode(child, out, (xmlNodePtr)out, NSXMLNodeOptionsNone);
	}
    }
  else
    {
      GSXMLOutputNode(self, out, (xmlNodePtr)out, NSXMLNodeOptionsNone);
    }
  length = xmlC14NDocDumpMemory(out, NULL, 0, NULL, comments ? 1 : 0, &bytes);
  if (length >= 0 && bytes != NULL)
    {
      result = AUTORELEASE([[NSString alloc] initWithBytes: bytes
						    length: length
						  encoding: NSUTF8StringEncoding]);
    }
  if (bytes != NULL)
    {
      xmlFree(bytes);
    }
  xmlFreeDoc(out);
  return result;
}

- (NSXMLNode*) childAtIndex: (NSUInteger)index
{
  xmlNodePtr childNode = [self _childNodeAtIndex: index];
  return [NSXMLNode _objectForNode: childNode];
}

- (NSUInteger) childCount
{
  NSUInteger count = 0;
  xmlNodePtr children = NULL;
  xmlNodePtr theNode = internal->node.node;

  if (!theNode)
    {
      return 0;
    }

  if ((theNode->type == XML_NAMESPACE_DECL)
    || (theNode->type == XML_ATTRIBUTE_NODE))
    {
      return 0;
    }

  for (children = theNode->children; children; children = children->next)
    {
      if (children->type != XML_DTD_NODE)
        {
          count++;
        }
    }

  return count;
}

- (NSArray*) children
{
  NSMutableArray *childrenArray = nil;

  if (NSXMLInvalidKind == internal->kind)
    {
      return nil;
    }
  else
    {
      xmlNodePtr children = NULL;
      xmlNodePtr theNode = internal->node.node;
      
      if ((theNode == NULL)
	|| (theNode->type == XML_NAMESPACE_DECL)
	|| (theNode->type == XML_ATTRIBUTE_NODE)
	|| (theNode->children == NULL))
	{
	  return nil;
	}

      for (children = theNode->children; children; children = children->next)
	{
	  NSXMLNode *n;

	  if (children->type == XML_DTD_NODE)
	    {
	      continue;
	    }
	  n = [NSXMLNode _objectForNode: children];
	  if (n != nil)
	    {
	      if (childrenArray == nil)
		{
		  childrenArray = [NSMutableArray array];
		}
	      [childrenArray addObject: n];
	    }
	}
    }
  return childrenArray;
}

- (id) copyWithZone: (NSZone*)zone
{
  NSXMLNode	*c = [[self class] allocWithZone: zone];
  xmlNodePtr	original = internal->node.node;
  xmlDocPtr	copyDoc;
  xmlNodePtr	newNode = GSXMLCopyTree(original, &copyDoc);

  c = [c _initWithNode: newNode kind: internal->kind];
  GSIVar(c, detached) = copyDoc;
  GSIVar(c, options) = internal->options;
  if (original->type == XML_DTD_NODE || GSXMLIsDeclaration(original))
    {
      return c;
    }
  GSXMLCopyPlaceholders(original, newNode);
  if (nil != internal->objectValue)
    {
      if (internal->kind == NSXMLElementKind
        || internal->kind == NSXMLDocumentKind)
        {
          ASSIGN(GSIVar(c, objectValue), internal->objectValue);
        }
      else
        {
          [c setObjectValue: internal->objectValue];
        }
    }
  return c;
}

- (NSString*) description
{
/* OSX simply uses the XML string value of a node as its description.
  return [NSString stringWithFormat:@"<%@ %@ %d>%@",
    NSStringFromClass([self class]),
    [self name], [self kind], [self XMLString]];
*/
  return [self XMLString];
}

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
      xmlNodePtr theNode = internal->node.node;
      NSArray *theSubNodes = [internal->subNodes copy];
      NSEnumerator *enumerator = [theSubNodes objectEnumerator];
      NSXMLNode *subNode;

      while ((subNode = [enumerator nextObject]) != nil)
        {
          [subNode detach];
        }
      RELEASE(theSubNodes);

      RELEASE(internal->objectValue);
      RELEASE(internal->subNodes);
      if (theNode)
        {
          if (theNode->type == XML_NAMESPACE_DECL)
            {
              ((xmlNsPtr)theNode)->_private = NULL;
              if (nil == internal->nsParent)
                {
                  xmlFreeNs((xmlNsPtr)theNode);
                }
            }
          else
            {
              theNode->_private = NULL;
              GSXMLFreeNode(theNode, internal->detached);
            }
        }
      GS_DESTROY_INTERNAL(NSXMLNode);
    }
  DEALLOC
}

- (void) detach
{
  xmlNodePtr theNode = internal->node.node;

  if (theNode && NSXMLDocumentKind != internal->kind)
    {
      NSXMLNode *parent = [self parent];

      if (theNode->type == XML_NAMESPACE_DECL)
        {
          /* Namespace declarations are special - they don't belong to documents
           * in the same way as regular nodes. Don't try to adopt them or create
           * a detached document for them. xmlUnlinkNode handles namespace nodes
           * specially.
           */
          if (parent != nil)
            {
              [(NSXMLElement*)parent removeNamespaceForPrefix: [self name]];
            }
          return;
        }
      else if (theNode->type == XML_DTD_NODE)
        {
          NSXMLNode	*owner = nil;

          if (internal->detached != NULL
            && theNode->doc == internal->detached)
            {
              return;
            }
          if (theNode->doc != NULL)
            {
              owner = (NSXMLNode*)theNode->doc->_private;
            }
          RETAIN(self);
          [self _moveDTDToDocument: NULL];
          [owner _removeSubNode: self];
          AUTORELEASE(self);
          return;
        }
      else if (GSXMLIsDeclaration(theNode))
        {
          if (parent != nil)
            {
              RETAIN(self);
              [self _moveToDTD: NULL before: NULL];
              [parent _removeSubNode: self];
              AUTORELEASE(self);
            }
          return;
        }
      else
        {
          xmlDocPtr	doc;

          if (theNode->doc != NULL && theNode->doc == internal->detached
            && theNode->parent == NULL)
            {
              return;
            }
          doc = GSXMLDetachNode(theNode);
          if (doc != NULL)
            {
              internal->detached = doc;
            }
        }

      if (parent)
	{
	  [parent _removeSubNode: self];
	}
    }
}

- (NSUInteger) hash
{
  return [[self name] hash];
}

- (NSUInteger) index
{
  xmlNodePtr theNode = internal->node.node;
  int count = 0;

  if (theNode->type == XML_NAMESPACE_DECL)
    {
      NSUInteger	i;

      i = [[(NSXMLElement*)internal->nsParent namespaces]
	indexOfObjectIdenticalTo: self];
      return (i == NSNotFound) ? 0 : i;
    }

  while ((theNode = theNode->prev))
    {
      if (theNode->type != XML_DTD_NODE)
        {
          count++; // count our earlier sibling nodes
        }
    }

  return count;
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
  void *theNode = NULL;
  xmlDocPtr holder = NULL;

  /*
   * We find the correct subclass for specific node kinds: 
   */
  switch (theKind)
    {
      case NSXMLDocumentKind: 
	theSubclass = [NSXMLDocument class];
	break;
	  
      case NSXMLInvalidKind: 
	theSubclass = [NSXMLNode class];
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

      case NSXMLNamespaceKind: 
	theSubclass = [NSXMLNode class];
	break;

      case NSXMLAttributeKind: 
      case NSXMLCommentKind: 
      case NSXMLProcessingInstructionKind: 
      case NSXMLTextKind: 
	break;

      case NSXMLAttributeDeclarationKind: 
	RELEASE(self);
	return nil;
	
      default: 
	theKind = NSXMLInvalidKind;
	theSubclass = [NSXMLNode class];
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

  /* If we are initializing for the correct class, we can actually perform
   * initializations: 
   */
  switch (theKind)
    {
      case NSXMLDocumentKind: 
	theNode = xmlNewDoc((xmlChar *)"1.0");
	xmlFree((xmlChar *)((xmlDocPtr)theNode)->version);
	((xmlDocPtr)theNode)->version = NULL;
	break;
	  
      case NSXMLInvalidKind: 
      case NSXMLElementKind: 
	theNode = xmlNewNode(NULL,(xmlChar *)"");
	break;
	
      case NSXMLDTDKind: 
	holder = GSXMLNewHolder(NULL, NULL, NULL);
	theNode = (xmlNodePtr)holder->intSubset;
	break;
	
      case NSXMLElementDeclarationKind: 
      case NSXMLEntityDeclarationKind: 
      case NSXMLNotationDeclarationKind:
	theNode = GSXMLNewDeclaration((theKind == NSXMLElementDeclarationKind)
	  ? XML_ELEMENT_DECL : ((theKind == NSXMLEntityDeclarationKind)
	  ? XML_ENTITY_DECL : XML_NOTATION_NODE), &holder);
	break;

      case NSXMLProcessingInstructionKind: 
	theNode = xmlNewPI((xmlChar *)"", (xmlChar *)"");
	break;

      case NSXMLCommentKind: 
	theNode = xmlNewComment((xmlChar *)"");
	break;

      case NSXMLTextKind: 
	if (theOptions & NSXMLNodeIsCDATA)
	  {
	    theNode = xmlNewCDataBlock(NULL, (xmlChar *)"", 0);
	  }
	else
	  {
	    theNode = xmlNewText((xmlChar *)"");
	  }
	break;

      case NSXMLNamespaceKind: 
	theNode = xmlNewNs(NULL,(xmlChar *)"",(xmlChar *)"");
	break;

      case NSXMLAttributeKind: 
	theNode = xmlNewProp(NULL,(xmlChar *)"",(xmlChar *)"");
	break;

      default: 
	break;
    }

  if (nil == (self = [self _initWithNode: theNode kind: theKind]))
    {
      return nil;
    }

  internal->detached = holder;
  internal->options = theOptions;
  return self;
}

- (BOOL) isEqual: (id)other
{
  if ([self kind] != [other kind])
    {
      return NO;
    }
  /*
  NSLog(@"self %@ other %@", self, other);
  NSLog(@"s sV '%@' oV '%@', other sV '%@' oV '%@'", [self stringValue], [self objectValue],
        [other stringValue], [other objectValue]);
  */
  return GSXMLIsEqualTree(internal->node.node, (xmlNodePtr)[other _node]);
}

- (NSXMLNodeKind) kind
{
  return internal->kind;
}

- (NSUInteger) level
{
  NSXMLNode *parent = [self parent];
  
  if (nil == parent)
    {
      return 0;
    }
  else
    {
      return [parent level] + 1;
    }
}

- (NSString*) localName
{
  xmlNodePtr theNode = internal->node.node;

  switch (internal->kind)
    {
      case NSXMLInvalidKind:
      case NSXMLTextKind:
      case NSXMLCommentKind:
      case NSXMLDocumentKind:
	return nil;
      default:
	break;
    }

  if (theNode->type == XML_NAMESPACE_DECL)
    {
      return StringFromXMLStringPtr(((xmlNs *)theNode)->prefix);
    }
  else
    {
      return StringFromXMLStringPtr(theNode->name);
    }
}

- (NSString*) name
{
  NSString *localName = [self localName];

  if (nil != localName)
    {
      NSString *prefix = [self prefix];

      if ((nil != prefix) && [prefix length] > 0)
        {
          return [NSString stringWithFormat: @"%@:%@", prefix, localName];
        }
    }

  return localName;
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
          candidate = [[self children] objectAtIndex: 0];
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
          NSUInteger theIndex = [candidate childCount] - 1;
          candidate = [[candidate children] objectAtIndex: theIndex];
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
  xmlNodePtr theNode = internal->node.node;

  if (NULL == theNode)
    {
      return nil;
    }
  if (XML_NAMESPACE_DECL == theNode->type)
    {
      return nil;
    }
  return [NSXMLNode _objectForNode: theNode->next];
}

- (id) objectValue
{
  return internal->objectValue;
}

- (NSXMLNode*) parent
{
  xmlNodePtr parent = NULL;
  xmlNodePtr theNode = internal->node.node;

  if (NULL == theNode)
    {
      return nil;
    }
  if (XML_NAMESPACE_DECL == theNode->type)
    {
      return internal->nsParent;
    }
  if (XML_DTD_NODE == theNode->type)
    {
      return nil;
    }

  parent = theNode->parent;
  if (GSXMLIsHolderDTD(parent))
    {
      return nil;
    }
  return [NSXMLNode _objectForNode: parent];
}

- (NSString*) prefix
{
  xmlNodePtr theNode = internal->node.node;

  if (NULL == theNode)
    {
      return nil;
    }
  switch (internal->kind)
    {
      case NSXMLElementKind:
      case NSXMLAttributeKind:
      case NSXMLInvalidKind:
	break;
      case NSXMLNamespaceKind:
      case NSXMLProcessingInstructionKind:
	return @"";
      case NSXMLElementDeclarationKind:
	return StringFromXMLStringPtr(((xmlElementPtr)theNode)->prefix);
      case NSXMLAttributeDeclarationKind:
	return StringFromXMLStringPtr(((xmlAttributePtr)theNode)->prefix);
      default:
	return nil;
    }
  if (XML_ATTRIBUTE_NODE == theNode->type)
    {
      xmlNsPtr	ns = ((xmlAttrPtr)theNode)->ns;

      return (NULL == ns) ? @"" : StringFromXMLStringPtr(ns->prefix);
    }
  if (XML_ELEMENT_NODE != theNode->type)
    {
      return @"";
    }
  if (theNode->ns == NULL)
    {
      return @"";
    }

  return StringFromXMLStringPtr(theNode->ns->prefix);
}

- (NSXMLNode*) previousNode
{
  return [self _nodeFollowingInNaturalDirection: NO];
}

- (NSXMLNode*) previousSibling
{
  xmlNodePtr theNode = internal->node.node;

  if (NULL == theNode)
    {
      return nil;
    }
  if (XML_NAMESPACE_DECL == theNode->type)
    {
      return nil;
    }
  return [NSXMLNode _objectForNode: theNode->prev];
}

- (NSXMLDocument*) rootDocument
{
  xmlNodePtr theNode = internal->node.node;

  if (NULL == theNode)
    {
      return nil;
    }
  if (XML_NAMESPACE_DECL == theNode->type)
    {
      return [internal->nsParent rootDocument];
    }
  if (NSXMLDocumentKind == internal->kind)
    {
      return (NSXMLDocument*)self;
    }
  if ((NULL == theNode->doc) || (NULL == theNode->doc->children))
    {
      // This is a standalone node, we still may have a private document,
      // but we don't want to return this.
      return nil;
    }
  if (theNode->doc == internal->detached)
    {
      return nil;	// the document is private from when we detached
    }

  return
    (NSXMLDocument *)[NSXMLNode _objectForNode: (xmlNodePtr)(theNode->doc)];
}

- (NSString*) stringValue
{
  xmlNodePtr theNode = internal->node.node;
  xmlChar *content;
  NSString *result = nil;

  if (theNode != NULL && GSXMLIsDeclaration(theNode))
    {
      return GSXMLDeclarationValue(theNode);
    }

  if (theNode != NULL && (theNode->type == XML_ELEMENT_NODE
    || theNode->type == XML_DOCUMENT_NODE))
    {
      NSMutableString	*s = [NSMutableString string];

      appendContent(theNode, s);
      return s;
    }
  content = xmlNodeGetContent(theNode);

  if (NULL != content)
    {
      result = StringFromXMLStringPtr(content);
      xmlFree(content);
    }
  else
    {
      result = @"";
    }

  return result;
}

- (void) setObjectValue: (id)value
{
  if (NSXMLDocumentKind == internal->kind)
    {
      ASSIGN(internal->objectValue, value);
      return;
    }
  [self setStringValue: (value == nil) ? nil : stringForObjectValue(value)];

  ASSIGN(internal->objectValue, value);
}

- (void) setName: (NSString *)name
{
  xmlNodePtr theNode = internal->node.node;

  switch (internal->kind)
    {
      case NSXMLInvalidKind:
      case NSXMLTextKind:
      case NSXMLCommentKind:
      case NSXMLDocumentKind:
	return;
      default:
	break;
    }
  
  if (GSXMLIsDeclaration(theNode))
    {
      GSXMLSetDeclarationName(theNode, name);
    }
  else if (theNode->type == XML_DTD_NODE)
    {
      GSXMLSetDTDName((xmlDtdPtr)theNode, name);
    }
  else if (theNode->type != XML_NAMESPACE_DECL
    && theNode->type != XML_ELEMENT_NODE
    && theNode->type != XML_ATTRIBUTE_NODE)
    {
      xmlNodeSetName(theNode, (name == nil) ? (const xmlChar *)"" : XMLSTRING(name));
    }
  else if (theNode->type == XML_NAMESPACE_DECL)
    {
      xmlNsPtr ns = (xmlNsPtr)theNode;

      if (ns->prefix != NULL)
        {
          xmlFree((xmlChar *)ns->prefix);
        }
      ns->prefix = [name length] > 0 ? XMLStringCopy(name) : NULL;
    }
  else
    {
      const xmlChar	*xmlName = XMLSTRING((name == nil) ? @"" : name);
      xmlChar		*prefix = NULL;
      xmlChar		*localName = xmlSplitQName2(xmlName, &prefix);
      const xmlChar	*href = NULL;
      xmlNsPtr		ns = NULL;

      if (internal->hasURI && theNode->ns != NULL)
        {
          href = theNode->ns->href;
        }
      if (prefix != NULL && xmlStrEqual(prefix, (const xmlChar *)"xmlns"))
        {
          xmlFree(localName);
          xmlFree(prefix);
          xmlNodeSetName(theNode, xmlName);
          theNode->ns = NULL;
          return;
        }
      if (prefix != NULL)
        {
          ns = GSXMLScopeNs(theNode, prefix);
          if (ns != NULL && internal->hasURI && !xmlStrEqual(ns->href, href))
            {
              ns = NULL;
            }
        }
      else if (internal->hasURI && href != NULL)
        {
          ns = (theNode->type == XML_ELEMENT_NODE)
            ? GSXMLScopeNs(theNode, NULL) : NULL;
          if (ns != NULL && !xmlStrEqual(ns->href, href))
            {
              ns = NULL;
            }
        }
      else if (theNode->type == XML_ELEMENT_NODE && !internal->hasURI)
        {
          ns = GSXMLScopeNs(theNode, NULL);
        }
      if (ns == NULL && (prefix != NULL || (internal->hasURI && href != NULL)))
        {
          ensure_oldNs(theNode);
          ns = GSXMLPlaceholderNs(theNode->doc, prefix,
            internal->hasURI ? href : NULL);
        }
      theNode->ns = ns;
      xmlNodeSetName(theNode, (localName == NULL) ? xmlName : localName);
      if (localName != NULL)
        {
          xmlFree(localName);
        }
      if (prefix != NULL)
        {
          xmlFree(prefix);
        }
    }
}

- (void) setStringValue: (NSString*)string
{
  [self setStringValue: string resolvingEntities: NO];
}

- (void) setStringValue: (NSString*)string resolvingEntities: (BOOL)resolve
{
  xmlNodePtr theNode = internal->node.node;

  if (NSXMLDocumentKind == internal->kind)
    {
      ASSIGNCOPY(internal->objectValue, string);
      return;
    }
  if (GSXMLIsDeclaration(theNode))
    {
      GSXMLSetDeclarationValue(theNode, string);
      return;
    }
  if (theNode->type == XML_NAMESPACE_DECL)
    {
      xmlNsPtr ns = (xmlNsPtr)theNode;
      if (ns->href != NULL)
        {
          xmlFree((xmlChar *)ns->href);
        }
      ns->href = XMLStringCopy(string);
    }
  else
    {
      // Remove all child nodes except attributes
      if (internal->subNodes)
        {
          NSArray *theSubNodes = [internal->subNodes copy];
          NSEnumerator *enumerator = [theSubNodes objectEnumerator];
          NSXMLNode *subNode;
          
          while ((subNode = [enumerator nextObject]) != nil)
            {
              if ([subNode kind] != NSXMLAttributeKind
                && [subNode kind] != NSXMLNamespaceKind)
                {
                  [subNode detach];
                }
            }
          RELEASE(theSubNodes);
        }

      if (resolve == YES)
        {
          xmlNodeSetContent(theNode, XMLSTRING(string));
        }
      else if (theNode->type == XML_ELEMENT_NODE
        || theNode->type == XML_ATTRIBUTE_NODE)
        {
          /* xmlNodeSetContent() parses entity references here. */
          xmlNodeSetContent(theNode, NULL);
          if ([string length] > 0
            || (string != nil && internal->kind == NSXMLElementKind))
            {
              xmlAddChild(theNode,
                xmlNewDocText(theNode->doc, XMLSTRING(string)));
            }
        }
      else
        {
          xmlNodeSetContent(theNode, XMLSTRING(string));
        }
    }
  ASSIGN(internal->objectValue, string);
}

- (void) setURI: (NSString*)URI
{
  xmlNodePtr theNode = internal->node.node;

  if (NSXMLInvalidKind == internal->kind)
    {
      return;
    }
  if ((theNode->type == XML_ATTRIBUTE_NODE)
    || (theNode->type == XML_ELEMENT_NODE))
    {
      const xmlChar	*prefix = (theNode->ns == NULL)
	? NULL : theNode->ns->prefix;
      xmlNsPtr		ns = NULL;

      internal->hasURI = YES;
      if (URI == nil && prefix == NULL)
        {
          theNode->ns = NULL;
          return;
        }
      if (URI != nil)
	{
	  ns = GSXMLDeclaredNs(theNode, prefix);
	  if (ns != NULL && !xmlStrEqual(ns->href, XMLSTRING(URI)))
	    {
	      ns = NULL;
	    }
	}
      if (ns == NULL)
        {
          ensure_oldNs(theNode);
	  ns = GSXMLPlaceholderNs(theNode->doc, prefix,
	    (URI == nil) ? NULL : XMLSTRING(URI));
        }
      theNode->ns = ns;
    }
}

- (NSString*) URI
{
  xmlNodePtr theNode = internal->node.node;

  if (NSXMLInvalidKind == internal->kind)
    {
      return nil;
    }
  if ((theNode->type == XML_ATTRIBUTE_NODE)
    || (theNode->type == XML_ELEMENT_NODE))
    {
      xmlNsPtr ns = theNode->ns;
      
      if ((ns != NULL) && (ns->href != NULL))
        {
          return StringFromXMLStringPtr(ns->href);
        }
    }

  return nil;
}

- (NSString*) XMLString
{
  return [self XMLStringWithOptions: NSXMLNodeOptionsNone];
}

- (NSString*) XMLStringWithOptions: (NSUInteger)theOptions
{
  xmlDocPtr	doc;
  NSData	*data = nil;

  switch (internal->kind)
    {
      case NSXMLElementKind:
      case NSXMLTextKind:
      case NSXMLCommentKind:
      case NSXMLProcessingInstructionKind:
	doc = GSXMLNewOutputDocument();
	GSXMLOutputNode(self, doc, (xmlNodePtr)doc, theOptions);
	if (doc->children != NULL)
	  {
	    data = GSXMLSavedNode(doc->children, "UTF-8");
	  }
	xmlFreeDoc(doc);
	return AUTORELEASE([[NSString alloc] initWithData: data
						 encoding: NSUTF8StringEncoding]);

      case NSXMLAttributeKind:
	{
	  xmlNodePtr	holder;
	  xmlAttrPtr	attr;
	  NSString	*s;

	  doc = GSXMLNewOutputDocument();
	  holder = xmlNewDocNode(doc, NULL, (const xmlChar *)"x", NULL);
	  xmlDocSetRootElement(doc, holder);
	  attr = xmlNewProp(holder, XMLSTRING([self name]),
	    XMLSTRING([self stringValue]));
	  data = GSXMLSavedNode((xmlNodePtr)attr, "UTF-8");
	  xmlFreeDoc(doc);
	  s = AUTORELEASE([[NSString alloc] initWithData: data
						encoding: NSUTF8StringEncoding]);
	  return [s stringByTrimmingCharactersInSet:
	    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	}

      case NSXMLElementDeclarationKind:
      case NSXMLAttributeDeclarationKind:
      case NSXMLEntityDeclarationKind:
      case NSXMLNotationDeclarationKind:
	return GSXMLDeclarationString(internal->node.node);

      case NSXMLDTDKind:
	{
	  NSMutableString	*s = [NSMutableString string];
	  xmlNodePtr		cur;

	  for (cur = internal->node.node->children; cur != NULL;
	    cur = cur->next)
	    {
	      NSString	*d = GSXMLDeclarationString(cur);

	      if ([d length] > 0)
		{
		  [s appendFormat: @"    %@\n", d];
		}
	    }
	  return s;
	}

      default:
	break;
    }
  return [self _XMLStringWithLibxmlOptions: theOptions];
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
	return [NSString stringWithFormat: @"%@[%lu]",
	  [self name], (unsigned long)position];
      default:
	if (p == nil)
	  {
	    return @"";
	  }
	return [NSString stringWithFormat: @"node()[%lu]",
	  (unsigned long)[self index] + 1];
    }
}

- (NSString*) XPath
{
  NSMutableArray	*steps = [NSMutableArray array];
  NSXMLNode		*step = self;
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
      while (step != top)
	{
	  [steps insertObject: [step _XPathStep] atIndex: 0];
	  step = [step parent];
	}
      return [@"/" stringByAppendingString:
	[steps componentsJoinedByString: @"/"]];
    }
  while (step != nil)
    {
      [steps insertObject: [step _XPathStep] atIndex: 0];
      step = [step parent];
    }
  return [steps componentsJoinedByString: @"/"];
}

- (NSArray*) nodesForXPath: (NSString*)anxpath error: (NSError**)error
{
  xmlNodePtr theNode = internal->node.node;

  if (NSXMLInvalidKind == internal->kind)
    {
      return nil;
    }
  if (theNode->type == XML_NAMESPACE_DECL)
    {
      return nil;
    }

  return execute_xpath(self, anxpath, nil, YES, error);
}

 - (NSArray*) objectsForXQuery: (NSString*)xquery
		     constants: (NSDictionary*)constants
		         error: (NSError**)error
{
  xmlNodePtr theNode = internal->node.node;

  if (NSXMLInvalidKind == internal->kind || theNode == NULL
    || theNode->type == XML_NAMESPACE_DECL)
    {
      return nil;
    }
  return execute_xpath(self, xquery, constants, NO, error);
}

- (NSArray*) objectsForXQuery: (NSString*)xquery error: (NSError**)error
{
  return [self objectsForXQuery: xquery
                      constants: nil
                          error: error];
}
@end

#else

#import "Foundation/NSException.h"
#import "Foundation/NSXMLNode.h"

@implementation NSXMLNode

+ (id) attributeWithName: (NSString*)name
	     stringValue: (NSString*)stringValue
{
  return nil;
}

+ (id) attributeWithName: (NSString*)name
		     URI: (NSString*)URI
	     stringValue: (NSString*)stringValue
{
  return nil;
}

+ (id) commentWithStringValue: (NSString*)stringValue
{
  return nil;
}

+ (id) DTDNodeWithXMLString: (NSString*)string
{
  return nil;
}

+ (id) document
{
  return nil;
}

+ (id) documentWithRootElement: (NSXMLElement*)element
{
  return nil;
}

+ (id) elementWithName: (NSString*)name
{
  return nil;
}

+ (id) elementWithName: (NSString*)name
	      children: (NSArray*)children
	    attributes: (NSArray*)attributes
{
  return nil;
}

+ (id) elementWithName: (NSString*)name
		   URI: (NSString*)URI
{
  return nil;
}

+ (id) elementWithName: (NSString*)name
	   stringValue: (NSString*)string
{
  return nil;
}

+ (NSString*) localNameForName: (NSString*)name
{
  return nil;
}

+ (id) namespaceWithName: (NSString*)name
	     stringValue: (NSString*)stringValue
{
  return nil;
}

+ (NSXMLNode*) predefinedNamespaceForPrefix: (NSString*)name
{
  return nil;
}

+ (NSString*) prefixForName: (NSString*)name
{
  return nil;
}

+ (id) processingInstructionWithName: (NSString*)name
			 stringValue: (NSString*)stringValue
{
  return nil;
}

+ (id) textWithStringValue: (NSString*)stringValue
{
  return nil;
}

- (NSString*) canonicalXMLStringPreservingComments: (BOOL)comments
{
  return nil;
}

- (NSXMLNode*) childAtIndex: (NSUInteger)index
{
  return nil;
}

- (NSUInteger) childCount
{
  return 0;
}

- (NSArray*) children
{
  return nil;
}

- (id) copyWithZone: (NSZone*)zone
{
  return nil;
}

- (void) detach
{
  [self notImplemented: _cmd];
}

- (NSUInteger) index
{
  return 0;
}

- (id) init
{
  NSString      *className = NSStringFromClass([self class]);

  DESTROY(self);
  [NSException raise: NSGenericException
              format: @"%@ - no libxml2 at configure time", className];
  return nil;
}

- (id) initWithKind: (NSXMLNodeKind)theKind
{
  return [self init];
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  return [self init];
}

- (NSXMLNodeKind) kind
{
  return 0;
}

- (NSUInteger) level
{
  return 0;
}

- (NSString*) localName
{
  return nil;
}

- (NSString*) name
{
  return nil;
}

- (NSXMLNode*) nextNode
{
  return nil;
}

- (NSXMLNode*) nextSibling
{
  return nil;
}

- (id) objectValue
{
  return nil;
}

- (NSXMLNode*) parent
{
  return nil;
}

- (NSString*) prefix
{
  return nil;
}

- (NSXMLNode*) previousNode
{
  return nil;
}

- (NSXMLNode*) previousSibling
{
  return nil;
}

- (NSXMLDocument*) rootDocument
{
  return nil;
}

- (NSString*) stringValue
{
  return nil;
}

- (void) setObjectValue: (id)value
{
  [self notImplemented: _cmd];
}

- (void) setName: (NSString *)name
{
  [self notImplemented: _cmd];
}

- (void) setStringValue: (NSString*)string
{
  [self notImplemented: _cmd];
}

- (void) setStringValue: (NSString*)string resolvingEntities: (BOOL)resolve
{
  [self notImplemented: _cmd];
}

- (void) setURI: (NSString*)URI
{
  [self notImplemented: _cmd];
}

- (NSString*) URI
{
  return nil;
}

- (NSString*) XMLString
{
  return nil;
}

- (NSString*) XMLStringWithOptions: (NSUInteger)theOptions
{
  return nil;
}

- (NSString*) XPath
{
  return nil;
}

- (NSArray*) nodesForXPath: (NSString*)anxpath error: (NSError**)error
{
  return nil;
}

 - (NSArray*) objectsForXQuery: (NSString*)xquery
		     constants: (NSDictionary*)constants
		         error: (NSError**)error
{
  return nil;
}

- (NSArray*) objectsForXQuery: (NSString*)xquery error: (NSError**)error
{
  return nil;
}
@end

#endif	/* HAVE_LIBXML */
