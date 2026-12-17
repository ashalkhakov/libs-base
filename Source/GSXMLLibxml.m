/* The NSXML classes' use of libxml2
   Copyright (C) 2026 Free Software Foundation, Inc.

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
#import "NSXMLPrivate.h"
#import "Foundation/NSCharacterSet.h"
#import "Foundation/NSError.h"
#import "Foundation/NSMapTable.h"
#import "Foundation/NSValue.h"
#import "Foundation/NSXMLParser.h"
#import "GNUstepBase/GSMime.h"

#if defined(HAVE_LIBXML)

/* Avoid problems on systems where the xml headers use 'id'
 */
#define	id	GSXMLID

#include <libxml/tree.h>
#include <libxml/entities.h>
#include <libxml/parser.h>
#include <libxml/parserInternals.h>
#include <libxml/HTMLparser.h>
#include <libxml/hash.h>
#include <libxml/valid.h>
#include <libxml/xmlmemory.h>
#include <libxml/xpath.h>
#include <libxml/xpathInternals.h>
#include <libxml/xinclude.h>
#include <libxml/xmlsave.h>
#include <libxml/xmlwriter.h>
#if defined(LIBXML_C14N_ENABLED)
#include <libxml/c14n.h>
#endif

#ifdef HAVE_LIBXSLT
#include <libxslt/xslt.h>
#include <libxslt/xsltInternals.h>
#include <libxslt/transform.h>
#include <libxslt/xsltutils.h>
#endif /* HAVE_LIBXSLT */

#undef	id

static NSString *
str(const xmlChar *s)
{
  if (s == NULL)
    {
      return nil;
    }
  return [NSString stringWithUTF8String: (const char*)s];
}

static NSString *
qualifiedName(const xmlChar *prefix, const xmlChar *name)
{
  if (prefix == NULL || *prefix == 0)
    {
      return str(name);
    }
  return [NSString stringWithFormat: @"%s:%s", prefix, name];
}

static NSError *
errorFrom(const xmlError *err, NSString *domain, NSString *fallback)
{
  NSString	*message = fallback;
  NSInteger	code = 0;

  if (err != NULL && err->code != 0)
    {
      NSString	*text = str((const xmlChar*)err->message);

      code = err->code;
      if (text != nil)
	{
	  message = [NSString stringWithFormat: @"Line %d: %@",
	    err->line, text];
	}
    }
  return [NSError errorWithDomain: domain
			     code: code
			 userInfo: [NSDictionary dictionaryWithObject: message
				    forKey: NSLocalizedDescriptionKey]];
}

static void
quietStructuredError(void *userData, const xmlError *error)
{
}

static const xmlError *
parserError(xmlParserCtxtPtr ctxt)
{
#if LIBXML_VERSION >= 21300
  return xmlCtxtGetLastError(ctxt);
#else
  return &ctxt->lastError;
#endif
}

static void
quietValidityMessage(void *context, const char *message, ...)
{
}

/* Makes NSXML nodes from libxml2 ones.  The class of each node is the one
 * the document's class gives in place of the standard one.
 */
@interface GSXMLLibxmlReader : NSObject
{
@public
  Class		documentClass;
  xmlDocPtr	doc;
  BOOL		preserveCDATA;
}
- (void) readChildren: (xmlNodePtr)first into: (NSXMLNode*)parent;
- (NSXMLDTD*) readDTD: (xmlDtdPtr)dtd into: (NSXMLDTD*)target;
@end

@implementation GSXMLLibxmlReader

- (NSXMLNode*) newNodeOfKind: (NSXMLNodeKind)kind options: (NSUInteger)options
{
  Class	cls;

  switch (kind)
    {
      case NSXMLElementKind:
	cls = [NSXMLElement class];
	break;
      case NSXMLDTDKind:
	cls = [NSXMLDTD class];
	break;
      case NSXMLElementDeclarationKind:
      case NSXMLEntityDeclarationKind:
      case NSXMLNotationDeclarationKind:
      case NSXMLAttributeDeclarationKind:
	cls = [NSXMLDTDNode class];
	break;
      default:
	cls = [NSXMLNode class];
	break;
    }
  if (documentClass != Nil)
    {
      cls = [documentClass replacementClassForClass: cls];
    }
  return [[cls alloc] initWithKind: kind options: options];
}

- (void) appendNode: (NSXMLNode*)node to: (NSXMLNode*)parent
{
  [parent _insertChild: node atIndex: [parent childCount]];
}

- (void) appendText: (const xmlChar*)content
	      CDATA: (BOOL)isCDATA
		 to: (NSXMLNode*)parent
{
  NSUInteger	count = [parent childCount];
  NSString	*text = str(content);
  NSXMLNode	*node;

  if ([text length] == 0)
    {
      return;
    }
  if (count > 0 && NO == isCDATA)
    {
      NSXMLNode	*last = [parent childAtIndex: count - 1];

      if ([last kind] == NSXMLTextKind
	&& 0 == ([last _options] & NSXMLNodeIsCDATA))
	{
	  [last setStringValue: [[last stringValue]
	    stringByAppendingString: text]];
	  return;
	}
    }
  node = [self newNodeOfKind: NSXMLTextKind
		     options: isCDATA ? NSXMLNodeIsCDATA : 0];
  [node setStringValue: text];
  [self appendNode: node to: parent];
  RELEASE(node);
}

- (void) readElement: (xmlNodePtr)cur into: (NSXMLNode*)parent
{
  NSXMLElement	*element;
  xmlNsPtr	ns;
  xmlAttrPtr	attr;

  element = (NSXMLElement*)[self newNodeOfKind: NSXMLElementKind options: 0];
  [element setName:
    qualifiedName((cur->ns != NULL) ? cur->ns->prefix : NULL, cur->name)];
  if (cur->ns != NULL && cur->ns->href != NULL)
    {
      [element setURI: str(cur->ns->href)];
    }
  for (ns = cur->nsDef; ns != NULL; ns = ns->next)
    {
      NSXMLNode	*n = [self newNodeOfKind: NSXMLNamespaceKind options: 0];

      [n setName: (ns->prefix == NULL) ? @"" : str(ns->prefix)];
      [n setStringValue: str(ns->href)];
      [element _appendNamespace: n];
      RELEASE(n);
    }
  for (attr = cur->properties; attr != NULL; attr = attr->next)
    {
      NSXMLNode	*a = [self newNodeOfKind: NSXMLAttributeKind options: 0];
      xmlChar	*value = xmlNodeGetContent((xmlNodePtr)attr);

      [a setName: qualifiedName((attr->ns != NULL) ? attr->ns->prefix : NULL,
	attr->name)];
      if (attr->ns != NULL && attr->ns->href != NULL)
	{
	  [a setURI: str(attr->ns->href)];
	}
      [a setStringValue: (value == NULL) ? @"" : str(value)];
      if (value != NULL)
	{
	  xmlFree(value);
	}
      [element _appendAttribute: a];
      RELEASE(a);
    }
  [self appendNode: element to: parent];
  RELEASE(element);
  [self readChildren: cur->children into: element];
}

- (void) readNode: (xmlNodePtr)cur into: (NSXMLNode*)parent
{
  NSXMLNode	*node = nil;

  switch (cur->type)
    {
      case XML_ELEMENT_NODE:
	[self readElement: cur into: parent];
	return;

      case XML_TEXT_NODE:
	[self appendText: cur->content CDATA: NO to: parent];
	return;

      case XML_CDATA_SECTION_NODE:
	[self appendText: cur->content CDATA: preserveCDATA to: parent];
	return;

      case XML_ENTITY_REF_NODE:
	{
	  xmlEntityPtr	ent = xmlGetDocEntity(doc, cur->name);

	  if (ent == NULL)
	    {
	      return;
	    }
	  if (ent->children != NULL
	    && ent->etype != XML_INTERNAL_PREDEFINED_ENTITY)
	    {
	      [self readChildren: ent->children into: parent];
	    }
	  else if (ent->content != NULL)
	    {
	      [self appendText: ent->content CDATA: NO to: parent];
	    }
	}
	return;

      case XML_COMMENT_NODE:
	node = [self newNodeOfKind: NSXMLCommentKind options: 0];
	[node setStringValue: str(cur->content)];
	break;

      case XML_PI_NODE:
	node = [self newNodeOfKind: NSXMLProcessingInstructionKind options: 0];
	[node setName: str(cur->name)];
	[node setStringValue: str(cur->content)];
	break;

      default:
	return;
    }
  [self appendNode: node to: parent];
  RELEASE(node);
}

- (void) readChildren: (xmlNodePtr)first into: (NSXMLNode*)parent
{
  xmlNodePtr	cur;

  for (cur = first; cur != NULL; cur = cur->next)
    {
      [self readNode: cur into: parent];
    }
}

static NSString *
quotedValue(const xmlChar *value)
{
  NSString	*s = str(value);

  if (s == nil)
    {
      s = @"";
    }
  if ([s rangeOfString: @"\""].length > 0)
    {
      return [NSString stringWithFormat: @"'%@'", s];
    }
  return [NSString stringWithFormat: @"\"%@\"", s];
}

#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
static NSString *
enumerationString(xmlEnumerationPtr e)
{
  NSMutableArray	*names = [NSMutableArray array];

  for (; e != NULL; e = e->next)
    {
      [names addObject: str(e->name)];
    }
  return [NSString stringWithFormat: @"(%@)",
    [names componentsJoinedByString: @" | "]];
}

- (NSXMLDTDNode*) readAttributeDeclaration: (xmlAttributePtr)a
{
  NSXMLDTDNode	*n;
  NSString	*type;
  NSString	*def;
  NSUInteger	kind;

  switch (a->atype)
    {
      case XML_ATTRIBUTE_ID:
	type = @"ID"; kind = NSXMLAttributeIDKind; break;
      case XML_ATTRIBUTE_IDREF:
	type = @"IDREF"; kind = NSXMLAttributeIDRefKind; break;
      case XML_ATTRIBUTE_IDREFS:
	type = @"IDREFS"; kind = NSXMLAttributeIDRefsKind; break;
      case XML_ATTRIBUTE_ENTITY:
	type = @"ENTITY"; kind = NSXMLAttributeEntityKind; break;
      case XML_ATTRIBUTE_ENTITIES:
	type = @"ENTITIES"; kind = NSXMLAttributeEntitiesKind; break;
      case XML_ATTRIBUTE_NMTOKEN:
	type = @"NMTOKEN"; kind = NSXMLAttributeNMTokenKind; break;
      case XML_ATTRIBUTE_NMTOKENS:
	type = @"NMTOKENS"; kind = NSXMLAttributeNMTokensKind; break;
      case XML_ATTRIBUTE_ENUMERATION:
	type = enumerationString(a->tree);
	kind = NSXMLAttributeEnumerationKind;
	break;
      case XML_ATTRIBUTE_NOTATION:
	type = [@"NOTATION " stringByAppendingString:
	  enumerationString(a->tree)];
	kind = NSXMLAttributeNotationKind;
	break;
      default:
	type = @"CDATA"; kind = NSXMLAttributeCDATAKind; break;
    }
  switch (a->def)
    {
      case XML_ATTRIBUTE_REQUIRED:
	def = @"#REQUIRED"; break;
      case XML_ATTRIBUTE_IMPLIED:
	def = @"#IMPLIED"; break;
      case XML_ATTRIBUTE_FIXED:
	def = [@"#FIXED " stringByAppendingString:
	  quotedValue(a->defaultValue)];
	break;
      default:
	def = quotedValue(a->defaultValue); break;
    }
  n = (NSXMLDTDNode*)[self newNodeOfKind: NSXMLAttributeDeclarationKind
				 options: 0];
  [n setName: str(a->name)];
  [n setDTDKind: kind];
  [n _setElementName: str(a->elem)];
  [n _setContent: [NSString stringWithFormat: @"%@ %@", type, def]];
  return n;
}

- (NSXMLDTDNode*) readElementDeclaration: (xmlElementPtr)e
{
  NSXMLDTDNode	*n;
  NSString	*content = @"";
  NSUInteger	kind;

  switch (e->etype)
    {
      case XML_ELEMENT_TYPE_EMPTY:
	content = @"EMPTY";
	kind = NSXMLElementDeclarationEmptyKind;
	break;
      case XML_ELEMENT_TYPE_ANY:
	content = @"ANY";
	kind = NSXMLElementDeclarationAnyKind;
	break;
      case XML_ELEMENT_TYPE_MIXED:
      case XML_ELEMENT_TYPE_ELEMENT:
	{
	  char	buf[5000];

	  buf[0] = 0;
	  if (e->content != NULL)
	    {
	      xmlSnprintfElementContent(buf, sizeof(buf), e->content, 1);
	    }
	  content = [NSString stringWithUTF8String: buf];
	  kind = (e->etype == XML_ELEMENT_TYPE_MIXED)
	    ? NSXMLElementDeclarationMixedKind
	    : NSXMLElementDeclarationElementKind;
	}
	break;
      default:
	kind = NSXMLElementDeclarationUndefinedKind;
	break;
    }
  n = (NSXMLDTDNode*)[self newNodeOfKind: NSXMLElementDeclarationKind
				 options: 0];
  [n setName: str(e->name)];
  [n setDTDKind: kind];
  [n setStringValue: content];
  return n;
}

#pragma GCC diagnostic pop

- (NSXMLDTDNode*) readEntityDeclaration: (xmlEntityPtr)e
{
  NSXMLDTDNode	*n;
  NSUInteger	kind;

  switch (e->etype)
    {
      case XML_EXTERNAL_GENERAL_PARSED_ENTITY:
	kind = NSXMLEntityParsedKind; break;
      case XML_EXTERNAL_GENERAL_UNPARSED_ENTITY:
	kind = NSXMLEntityUnparsedKind; break;
      case XML_INTERNAL_PARAMETER_ENTITY:
      case XML_EXTERNAL_PARAMETER_ENTITY:
	kind = NSXMLEntityParameterKind; break;
      case XML_INTERNAL_PREDEFINED_ENTITY:
	kind = NSXMLEntityPredefined; break;
      default:
	kind = NSXMLEntityGeneralKind; break;
    }
  n = (NSXMLDTDNode*)[self newNodeOfKind: NSXMLEntityDeclarationKind
				 options: 0];
  [n setName: str(e->name)];
  [n setDTDKind: kind];
  [n setPublicID: str(e->ExternalID)];
  [n setSystemID: str(e->SystemID)];
  if (kind == NSXMLEntityUnparsedKind)
    {
      [n setNotationName: str(e->content)];
    }
  else if (e->SystemID == NULL)
    {
      [n setStringValue: str(e->content)];
    }
  return n;
}

static void
collectNotation(void *payload, void *data, const xmlChar *name)
{
  [(NSMutableArray*)data addObject:
    [NSValue valueWithPointer: payload]];
}

- (NSXMLDTD*) readDTD: (xmlDtdPtr)dtd into: (NSXMLDTD*)target
{
  xmlNodePtr		cur;
  NSMutableArray	*notations = [NSMutableArray array];
  NSEnumerator		*e;
  NSValue		*v;

  if (target == nil)
    {
      target = AUTORELEASE((NSXMLDTD*)[self newNodeOfKind: NSXMLDTDKind
						  options: 0]);
    }
  if (dtd->name != NULL)
    {
      [target setName: str(dtd->name)];
    }
  [target setPublicID: str(dtd->ExternalID)];
  [target setSystemID: str(dtd->SystemID)];
  for (cur = dtd->children; cur != NULL; cur = cur->next)
    {
      NSXMLNode	*n = nil;

      switch (cur->type)
	{
	  case XML_ELEMENT_DECL:
	    n = [self readElementDeclaration: (xmlElementPtr)cur];
	    break;
	  case XML_ATTRIBUTE_DECL:
	    n = [self readAttributeDeclaration: (xmlAttributePtr)cur];
	    break;
	  case XML_ENTITY_DECL:
	    n = [self readEntityDeclaration: (xmlEntityPtr)cur];
	    break;
	  case XML_COMMENT_NODE:
	    n = [self newNodeOfKind: NSXMLCommentKind options: 0];
	    [n setStringValue: str(cur->content)];
	    break;
	  case XML_PI_NODE:
	    n = [self newNodeOfKind: NSXMLProcessingInstructionKind options: 0];
	    [n setName: str(cur->name)];
	    [n setStringValue: str(cur->content)];
	    break;
	  default:
	    break;
	}
      if (n != nil)
	{
	  [self appendNode: n to: target];
	  RELEASE(n);
	}
    }
  if (dtd->notations != NULL)
    {
      xmlHashScan((xmlHashTablePtr)dtd->notations,
	(xmlHashScanner)collectNotation, notations);
    }
  e = [notations objectEnumerator];
  while ((v = [e nextObject]) != nil)
    {
      xmlNotationPtr	notation = [v pointerValue];
      NSXMLDTDNode	*n;

      n = (NSXMLDTDNode*)[self newNodeOfKind: NSXMLNotationDeclarationKind
				     options: 0];
      [n setName: str(notation->name)];
      [n setPublicID: str(notation->PublicID)];
      [n setSystemID: str(notation->SystemID)];
      [self appendNode: n to: target];
      RELEASE(n);
    }
  return target;
}

- (void) readDocument: (xmlDocPtr)xdoc into: (NSXMLDocument*)document
{
  doc = xdoc;
  [document _setVersionString:
    (xdoc->version == NULL) ? @"1.0" : str(xdoc->version)];
  [document setCharacterEncoding:
    (xdoc->encoding == NULL) ? @"UTF-8" : str(xdoc->encoding)];
  [document _setStandaloneValue: xdoc->standalone];
  if (xdoc->intSubset != NULL)
    {
      [document setDTD: [self readDTD: xdoc->intSubset into: nil]];
    }
  [self readChildren: xdoc->children into: document];
}

@end

/* A libxml2 copy of an NSXML tree, for the services that work on libxml2
 * trees.  Each libxml2 node knows the NSXML node it copies.
 */
@interface GSXMLLibxmlCopy : NSObject
{
@public
  xmlDocPtr	doc;
  xmlNodePtr	topNode;
  NSXMLNode	*top;
  NSMapTable	*nodes;
  BOOL		forOutput;
  NSUInteger	options;
}
- (id) initWithTop: (NSXMLNode*)aNode;
- (id) initWithTop: (NSXMLNode*)aNode
	 forOutput: (BOOL)output
	   options: (NSUInteger)theOptions;
- (xmlNodePtr) libxmlNodeFor: (NSXMLNode*)aNode;
- (NSXMLNode*) nodeFor: (xmlNodePtr)aNode;
- (void) copyChildrenOf: (NSXMLElement*)element into: (xmlNodePtr)x;
- (xmlNodePtr) copyNode: (NSXMLNode*)node into: (xmlNodePtr)parent;
@end

@implementation GSXMLLibxmlCopy

static void
appendChild(xmlNodePtr parent, xmlNodePtr child)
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

static const xmlChar *
xstr(NSString *s)
{
  return (const xmlChar*)[s UTF8String];
}

/* The namespace with prefix bound to uri in scope at node, declaring it
 * there if none is.
 */
static xmlNsPtr
namespaceFor(xmlDocPtr doc, xmlNodePtr node, NSString *prefix, NSString *uri,
  BOOL forAttribute)
{
  const xmlChar	*p = ([prefix length] > 0) ? xstr(prefix) : NULL;
  xmlNsPtr	ns;
  int		i;

  ns = xmlSearchNs(doc, node, p);
  if (ns != NULL && xmlStrEqual(ns->href, xstr(uri)))
    {
      return ns;
    }
  if (p == NULL && forAttribute)
    {
      ns = xmlSearchNsByHref(doc, node, xstr(uri));
      if (ns != NULL && ns->prefix != NULL)
	{
	  return ns;
	}
      for (i = 0; ns == NULL || ns->prefix == NULL; i++)
	{
	  NSString	*made = [NSString stringWithFormat: @"ns%d", i];

	  if (xmlSearchNs(doc, node, xstr(made)) == NULL)
	    {
	      return xmlNewNs(node, xstr(uri), xstr(made));
	    }
	}
    }
  return xmlNewNs(node, xstr(uri), p);
}

- (xmlAttrPtr) copyAttribute: (NSXMLNode*)attribute into: (xmlNodePtr)element
{
  NSString	*aURI = forOutput ? nil : [attribute URI];
  xmlAttrPtr	a;

  if ([aURI length] > 0)
    {
      a = xmlNewNsProp(element,
	namespaceFor(doc, element, [attribute prefix], aURI, YES),
	xstr([attribute localName]), xstr([attribute stringValue]));
    }
  else
    {
      a = xmlNewProp(element, xstr([attribute name]),
	xstr([attribute stringValue]));
    }
  if (a != NULL)
    {
      a->_private = attribute;
      NSMapInsert(nodes, attribute, a);
    }
  return a;
}

static xmlNodePtr
newLineBreak(xmlDocPtr doc, NSUInteger level)
{
  NSUInteger	spaces = (level > 1) ? 4 * (level - 1) : 0;
  NSString	*s;

  s = [@"\n" stringByPaddingToLength: spaces + 1
			  withString: @" "
		     startingAtIndex: 0];
  return xmlNewDocText(doc, xstr(s));
}

static BOOL
isText(NSXMLNode *node)
{
  return ([node kind] == NSXMLTextKind) ? YES : NO;
}

- (void) copyChildrenOf: (NSXMLElement*)element into: (xmlNodePtr)x
{
  NSArray	*children = [element children];
  NSUInteger	count = [children count];
  BOOL		pretty;
  NSUInteger	i;

  pretty = (forOutput && (options & NSXMLNodePrettyPrint)) ? YES : NO;
  for (i = 0; i < count; i++)
    {
      NSXMLNode	*n = [children objectAtIndex: i];

      if (pretty && NO == isText((i == 0) ? n : [children objectAtIndex: i - 1]))
	{
	  appendChild(x, newLineBreak(doc, [n level]));
	}
      [self copyNode: n into: x];
    }
  if (pretty && count > 0 && NO == isText([children lastObject]))
    {
      appendChild(x, newLineBreak(doc, [element level]));
    }
}

- (xmlNodePtr) copyNode: (NSXMLNode*)node into: (xmlNodePtr)parent
{
  NSString	*value = [node stringValue];
  xmlNodePtr	x = NULL;

  switch ([node kind])
    {
      case NSXMLElementKind:
	{
	  NSXMLElement	*element = (NSXMLElement*)node;
	  NSEnumerator	*e;
	  NSXMLNode	*n;
	  NSString	*uri = [element URI];

	  x = xmlNewDocNode(doc, NULL, xstr([element localName]), NULL);
	  appendChild(parent, x);
	  e = [[element namespaces] objectEnumerator];
	  while ((n = [e nextObject]) != nil)
	    {
	      xmlNsPtr	ns;

	      ns = xmlNewNs(x, xstr([n stringValue]),
		([[n name] length] > 0) ? xstr([n name]) : NULL);
	      if (ns != NULL)
		{
		  ns->_private = n;
		}
	    }
	  if (forOutput)
	    {
	      xmlNodeSetName(x, xstr([element name]));
	    }
	  else
	    {
	      if (node == top && [node parent] != nil)
		{
		  NSXMLNode	*above;

		  for (above = [node parent];
		    [above kind] == NSXMLElementKind;
		    above = [above parent])
		    {
		      e = [[(NSXMLElement*)above namespaces] objectEnumerator];
		      while ((n = [e nextObject]) != nil)
			{
			  const xmlChar	*p;

			  p = ([[n name] length] > 0) ? xstr([n name]) : NULL;
			  if (xmlSearchNs(doc, x, p) == NULL)
			    {
			      xmlNewNs(x, xstr([n stringValue]), p);
			    }
			}
		    }
		}
	      if ([uri length] > 0)
		{
		  xmlSetNs(x, namespaceFor(doc, x, [element prefix], uri, NO));
		}
	      else if ([[element prefix] length] > 0)
		{
		  xmlNodeSetName(x, xstr([element name]));
		}
	    }
	  e = [[element attributes] objectEnumerator];
	  while ((n = [e nextObject]) != nil)
	    {
	      [self copyAttribute: n into: x];
	    }
	  [self copyChildrenOf: element into: x];
	  if (forOutput && x->children == NULL
	    && ((options & NSXMLNodeExpandEmptyElement)
	      || 0 == ((options | [element _options])
		& NSXMLNodeCompactEmptyElement)))
	    {
	      appendChild(x, xmlNewDocText(doc, (const xmlChar*)""));
	    }
	}
	break;

      case NSXMLTextKind:
	if ([node _options] & NSXMLNodeIsCDATA)
	  {
	    const char	*s = [value UTF8String];

	    x = xmlNewCDataBlock(doc, (const xmlChar*)s, (int)strlen(s));
	  }
	else
	  {
	    x = xmlNewDocText(doc, xstr(value));
	  }
	appendChild(parent, x);
	break;

      case NSXMLCommentKind:
	x = xmlNewDocComment(doc, xstr(value));
	appendChild(parent, x);
	break;

      case NSXMLProcessingInstructionKind:
	x = xmlNewDocPI(doc, xstr([node name]),
	  ([value length] > 0) ? xstr(value) : NULL);
	appendChild(parent, x);
	break;

      default:
	return NULL;
    }
  x->_private = node;
  NSMapInsert(nodes, node, x);
  return x;
}

- (void) dealloc
{
  if (doc != NULL)
    {
      xmlFreeDoc(doc);
    }
  if (nodes != nil)
    {
      NSFreeMapTable(nodes);
    }
  DEALLOC
}

static const xmlChar *
xoptstr(NSString *s)
{
  return (s == nil) ? NULL : xstr(s);
}

static void
writeDeclaration(xmlTextWriterPtr w, NSXMLDTDNode *node)
{
  NSString	*name = [node name];
  NSString	*value = [node stringValue];
  NSString	*publicID = [node publicID];
  NSString	*systemID = [node systemID];

  if (name == nil)
    {
      return;
    }
  switch ([node kind])
    {
      case NSXMLElementDeclarationKind:
	if ([value length] == 0)
	  {
	    value = ([node DTDKind] == NSXMLElementDeclarationEmptyKind)
	      ? @"EMPTY" : @"ANY";
	  }
	xmlTextWriterWriteDTDElement(w, xstr(name), xstr(value));
	break;

      case NSXMLAttributeDeclarationKind:
	if ([node _elementName] != nil)
	  {
	    NSString	*content = [node _content];

	    xmlTextWriterWriteDTDAttlist(w, xstr([node _elementName]),
	      xstr([NSString stringWithFormat: @"%@ %@", name,
		(content == nil) ? @"CDATA #IMPLIED" : content]));
	  }
	break;

      case NSXMLEntityDeclarationKind:
	{
	  int	pe = ([node DTDKind] == NSXMLEntityParameterKind) ? 1 : 0;

	  if (publicID != nil || systemID != nil)
	    {
	      xmlTextWriterWriteDTDExternalEntity(w, pe, xstr(name),
		xoptstr(publicID), xstr((systemID == nil) ? @"" : systemID),
		xoptstr([node notationName]));
	    }
	  else
	    {
	      xmlChar	quote = '"';

	      if (value == nil)
		{
		  value = @"";
		}
	      if ([value rangeOfString: @"\""].length > 0)
		{
		  if ([value rangeOfString: @"'"].length == 0)
		    {
		      quote = '\'';
		    }
		  else
		    {
		      value = [value stringByReplacingOccurrencesOfString: @"\""
							       withString: @"&#34;"];
		    }
		}
	      value = [value stringByReplacingOccurrencesOfString: @"%"
						       withString: @"&#37;"];
	      xmlTextWriterSetQuoteChar(w, quote);
	      xmlTextWriterWriteDTDInternalEntity(w, pe, xstr(name), xstr(value));
	      xmlTextWriterSetQuoteChar(w, '"');
	    }
	}
	break;

      case NSXMLNotationDeclarationKind:
	xmlTextWriterWriteDTDNotation(w, xstr(name), xoptstr(publicID),
	  (publicID == nil && systemID == nil) ? xstr(@"") : xoptstr(systemID));
	break;

      default:
	break;
    }
}

static xmlDocPtr
newDocumentWithDTD(NSString *name, NSString *publicID, NSString *systemID,
  NSArray *declarations)
{
  const xmlChar		*n = xstr(([name length] > 0) ? name : @"x");
  xmlBufferPtr		buffer = xmlBufferCreate();
  xmlTextWriterPtr	w;
  xmlDocPtr		d = NULL;

  if (buffer == NULL)
    {
      return NULL;
    }
  w = xmlNewTextWriterMemory(buffer, 0);
  if (w != NULL)
    {
      NSEnumerator	*e = [declarations objectEnumerator];
      NSXMLNode		*declaration;

      xmlTextWriterStartDTD(w, n, xoptstr(publicID),
	(publicID != nil || systemID != nil)
	? xstr((systemID == nil) ? @"" : systemID) : NULL);
      while ((declaration = [e nextObject]) != nil)
	{
	  writeDeclaration(w, (NSXMLDTDNode*)declaration);
	}
      xmlTextWriterEndDTD(w);
      xmlTextWriterStartElement(w, n);
      xmlTextWriterEndElement(w);
      xmlFreeTextWriter(w);
      d = xmlReadMemory((const char*)xmlBufferContent(buffer),
	(int)xmlBufferLength(buffer), NULL, "UTF-8",
	XML_PARSE_NOERROR | XML_PARSE_NOWARNING | XML_PARSE_NONET);
    }
  xmlBufferFree(buffer);
  if (d != NULL)
    {
      xmlNodePtr	root = xmlDocGetRootElement(d);

      if (root != NULL)
	{
	  xmlUnlinkNode(root);
	  xmlFreeNode(root);
	}
    }
  return d;
}

static xmlDocPtr
newDocumentForDTD(NSXMLDTD *dtd)
{
  xmlDocPtr	d;

  d = newDocumentWithDTD([dtd name], [dtd publicID], [dtd systemID],
    [dtd children]);
  if (d == NULL)
    {
      d = xmlNewDoc((const xmlChar*)"1.0");
      xmlCreateIntSubset(d, xstr(([[dtd name] length] > 0) ? [dtd name] : @"x"),
	xoptstr([dtd publicID]), xoptstr([dtd systemID]));
    }
  return d;
}

static void
replaceString(void *field, NSString *value)
{
  xmlChar	**f = (xmlChar**)field;

  if (*f != NULL)
    {
      xmlFree(*f);
    }
  *f = (value == nil) ? NULL : xmlStrdup(xstr(value));
}

- (id) initWithTop: (NSXMLNode*)aNode
{
  return [self initWithTop: aNode forOutput: NO options: 0];
}

- (id) initWithTop: (NSXMLNode*)aNode
	 forOutput: (BOOL)output
	   options: (NSUInteger)theOptions
{
  if ((self = [super init]) != nil)
    {
      xmlNodePtr	holder;

      top = aNode;
      forOutput = output;
      options = theOptions;
      nodes = NSCreateMapTable(NSNonOwnedPointerMapKeyCallBacks,
	NSNonOwnedPointerMapValueCallBacks, 0);
      switch ([aNode kind])
	{
	  case NSXMLDocumentKind:
	    {
	      NSXMLDocument	*document = (NSXMLDocument*)aNode;
	      NSEnumerator	*e = [[document children] objectEnumerator];
	      NSXMLNode		*n;

	      if ([document DTD] != nil)
		{
		  doc = newDocumentForDTD([document DTD]);
		}
	      else
		{
		  doc = xmlNewDoc((const xmlChar*)"1.0");
		}
	      if ([document _versionString] != nil)
		{
		  replaceString(&doc->version, [document _versionString]);
		}
	      replaceString(&doc->encoding, [document characterEncoding]);
	      replaceString(&doc->URL, [document URI]);
	      doc->standalone = ([document _standaloneValue] == 1) ? 1 : -1;
	      topNode = (xmlNodePtr)doc;
	      NSMapInsert(nodes, aNode, doc);
	      while ((n = [e nextObject]) != nil)
		{
		  [self copyNode: n into: (xmlNodePtr)doc];
		}
	    }
	    break;

	  case NSXMLDTDKind:
	    doc = newDocumentForDTD((NSXMLDTD*)aNode);
	    topNode = (xmlNodePtr)doc->intSubset;
	    break;

	  case NSXMLElementDeclarationKind:
	  case NSXMLAttributeDeclarationKind:
	  case NSXMLEntityDeclarationKind:
	  case NSXMLNotationDeclarationKind:
	    doc = newDocumentWithDTD(nil, nil, nil,
	      [NSArray arrayWithObject: aNode]);
	    if (doc == NULL)
	      {
		doc = xmlNewDoc((const xmlChar*)"1.0");
	      }
	    else if (doc->intSubset != NULL)
	      {
		topNode = doc->intSubset->children;
	      }
	    break;

	  case NSXMLAttributeKind:
	    doc = xmlNewDoc((const xmlChar*)"1.0");
	    holder = xmlNewDocNode(doc, NULL, (const xmlChar*)"x", NULL);
	    xmlDocSetRootElement(doc, holder);
	    topNode = (xmlNodePtr)[self copyAttribute: aNode into: holder];
	    break;

	  case NSXMLNamespaceKind:
	    doc = xmlNewDoc((const xmlChar*)"1.0");
	    holder = xmlNewDocNode(doc, NULL, (const xmlChar*)"x", NULL);
	    xmlDocSetRootElement(doc, holder);
	    topNode = (xmlNodePtr)xmlNewNs(holder, xstr([aNode stringValue]),
	      ([[aNode name] length] > 0) ? xstr([aNode name]) : NULL);
	    break;

	  default:
	    doc = xmlNewDoc((const xmlChar*)"1.0");
	    topNode = [self copyNode: aNode into: (xmlNodePtr)doc];
	    break;
	}
      if (forOutput && doc->encoding == NULL)
	{
	  replaceString(&doc->encoding, @"UTF-8");
	}
      doc->_private = aNode;
    }
  return self;
}

- (xmlNodePtr) libxmlNodeFor: (NSXMLNode*)aNode
{
  return (xmlNodePtr)NSMapGet(nodes, aNode);
}

- (NSXMLNode*) nodeFor: (xmlNodePtr)aNode
{
  if (aNode == NULL)
    {
      return nil;
    }
  if (aNode->type == XML_NAMESPACE_DECL)
    {
      xmlNsPtr		ns = (xmlNsPtr)aNode;
      NSXMLNode		*owner = nil;
      NSString		*prefix;

      if (ns->_private != NULL)
	{
	  return (NSXMLNode*)ns->_private;
	}
      prefix = (ns->prefix == NULL) ? @"" : str(ns->prefix);
      if (ns->next != NULL && ns->next->type == XML_ELEMENT_NODE)
	{
	  owner = [self nodeFor: (xmlNodePtr)ns->next];
	}
      if ([prefix isEqualToString: @"xml"])
	{
	  return [NSXMLNode predefinedNamespaceForPrefix: prefix];
	}
      return [(NSXMLElement*)owner resolveNamespaceForName:
	[prefix stringByAppendingString: @":x"]];
    }
  if (aNode->type == XML_DOCUMENT_NODE)
    {
      return ([top kind] == NSXMLDocumentKind) ? top : nil;
    }
  if (aNode->_private == NULL && aNode->parent != NULL
    && aNode->parent->type == XML_ATTRIBUTE_NODE)
    {
      return [self nodeFor: aNode->parent];
    }
  return (NSXMLNode*)aNode->_private;
}

@end

static int
parseOptions(NSUInteger mask)
{
  int	options = XML_PARSE_NOERROR | XML_PARSE_NOWARNING;

  if (0 == (mask & NSXMLNodePreserveWhitespace))
    {
      options |= XML_PARSE_NOBLANKS;
    }
  if (0 == (mask & NSXMLNodePreserveCDATA))
    {
      options |= XML_PARSE_NOCDATA;
    }
  if (mask & NSXMLNodeLoadExternalEntitiesAlways)
    {
      options |= XML_PARSE_NOENT | XML_PARSE_DTDLOAD;
    }
  else
    {
      options |= XML_PARSE_NONET;
    }
  if (mask & NSXMLDocumentValidate)
    {
      options |= XML_PARSE_DTDLOAD;
    }
  if (mask & NSXMLDocumentTidyXML)
    {
      options |= XML_PARSE_RECOVER;
    }
  if (mask & NSXMLDocumentXInclude)
    {
      options |= XML_PARSE_XINCLUDE;
    }
  return options;
}

static xmlSaveCtxtPtr
newSaveContext(xmlBufferPtr buffer, const char *encoding, BOOL declaration)
{
  int		saveOptions = 0;

#if LIBXML_VERSION >= 20702
  saveOptions |= XML_SAVE_AS_XML;
#endif
  if (NO == declaration)
    {
      saveOptions |= XML_SAVE_NO_DECL;
    }
  return xmlSaveToBuffer(buffer, encoding, saveOptions);
}

/* Writes declarations, each on a line of its own and indented as in a
 * DTD when indented is YES, or else one after another.
 */
static NSData *
declarationsData(NSArray *declarations, BOOL indented)
{
  xmlBufferPtr		buffer = xmlBufferCreate();
  xmlTextWriterPtr	w;
  NSData		*result = nil;

  if (buffer == NULL)
    {
      return nil;
    }
  w = xmlNewTextWriterMemory(buffer, 0);
  if (w != NULL)
    {
      NSEnumerator	*e = [declarations objectEnumerator];
      NSXMLNode		*declaration;

      while ((declaration = [e nextObject]) != nil)
	{
	  if (indented)
	    {
	      xmlTextWriterWriteRaw(w, (const xmlChar*)"    ");
	    }
	  writeDeclaration(w, (NSXMLDTDNode*)declaration);
	  if (indented)
	    {
	      xmlTextWriterWriteRaw(w, (const xmlChar*)"\n");
	    }
	}
      xmlFreeTextWriter(w);
      result = [NSData dataWithBytes: xmlBufferContent(buffer)
			      length: xmlBufferLength(buffer)];
    }
  xmlBufferFree(buffer);
  return result;
}

/* The document type declaration of a document with dtd: its internal
 * subset has a declaration on each line.
 */
static NSString *
doctypeString(NSXMLDTD *dtd)
{
  xmlBufferPtr		buffer = xmlBufferCreate();
  xmlTextWriterPtr	w;
  NSString		*result = nil;

  if (buffer == NULL)
    {
      return nil;
    }
  w = xmlNewTextWriterMemory(buffer, 0);
  if (w != NULL)
    {
      NSEnumerator	*e = [[dtd children] objectEnumerator];
      NSXMLNode		*declaration;
      NSString		*publicID = [dtd publicID];
      NSString		*systemID = [dtd systemID];

      xmlTextWriterStartDTD(w,
	xstr(([[dtd name] length] > 0) ? [dtd name] : @"x"),
	xoptstr(publicID), (publicID != nil || systemID != nil)
	? xstr((systemID == nil) ? @"" : systemID) : NULL);
      while ((declaration = [e nextObject]) != nil)
	{
	  xmlTextWriterWriteRaw(w, (const xmlChar*)"\n    ");
	  writeDeclaration(w, (NSXMLDTDNode*)declaration);
	}
      if ([dtd childCount] > 0)
	{
	  xmlTextWriterWriteRaw(w, (const xmlChar*)"\n");
	}
      xmlTextWriterEndDTD(w);
      xmlFreeTextWriter(w);
      result = AUTORELEASE([[NSString alloc]
	initWithBytes: xmlBufferContent(buffer)
	       length: xmlBufferLength(buffer)
	     encoding: NSUTF8StringEncoding]);
    }
  xmlBufferFree(buffer);
  return result;
}

static NSData *
dataFromBuffer(xmlBufferPtr buffer)
{
  return [NSData dataWithBytes: xmlBufferContent(buffer)
			length: xmlBufferLength(buffer)];
}

@implementation GSXMLLibxml

+ (void) initialize
{
  if (self == [GSXMLLibxml class])
    {
      xmlCheckVersion(LIBXML_VERSION);

      // Protect against libxml2 not being correctly set up on Windows.
      // See: http://www.linuxquestions.org/questions/programming-9/%5Bsolved%5Dusing-libxml2-on-mingw-xmlfree-crashes-839802/
      if (!xmlFree)
        {
          xmlMemGet(&xmlFree, &xmlMalloc, &xmlRealloc, NULL);
        }
    }
}

+ (BOOL) readData: (NSData*)data
	  options: (NSUInteger)mask
     intoDocument: (NSXMLDocument*)document
	    error: (NSError**)error
{
  GSXMLLibxmlReader	*reader;
  xmlDocPtr		xdoc;
  BOOL			html = (mask & NSXMLDocumentTidyHTML) ? YES : NO;

  if ([data length] == 0)
    {
      if (error != NULL)
	{
	  *error = [NSError errorWithDomain: NSXMLParserErrorDomain
				       code: XML_ERR_DOCUMENT_EMPTY
				   userInfo: [NSDictionary
	    dictionaryWithObject: @"zero length data"
			  forKey: NSLocalizedDescriptionKey]];
	}
      return NO;
    }
  if (html)
    {
      int	options = HTML_PARSE_RECOVER | HTML_PARSE_NOERROR
	| HTML_PARSE_NOWARNING | HTML_PARSE_NONET;

      if (0 == (mask & NSXMLNodePreserveWhitespace))
	{
	  options |= HTML_PARSE_NOBLANKS;
	}
      xdoc = htmlReadMemory([data bytes], (int)[data length], NULL, NULL,
	options);
      if (xdoc == NULL)
	{
	  if (error != NULL)
	    {
	      *error = errorFrom(xmlGetLastError(), NSXMLParserErrorDomain,
		@"unable to parse HTML");
	    }
	  return NO;
	}
    }
  else
    {
      xmlParserCtxtPtr	ctxt = xmlNewParserCtxt();
      int		options = parseOptions(mask);

      if (ctxt == NULL)
	{
	  return NO;
	}
      xdoc = xmlCtxtReadMemory(ctxt, [data bytes], (int)[data length],
	NULL, NULL, options);
      if (xdoc == NULL
	|| (0 == (options & XML_PARSE_RECOVER)
	  && (!ctxt->wellFormed || !ctxt->nsWellFormed)))
	{
	  if (error != NULL)
	    {
	      *error = errorFrom(parserError(ctxt), NSXMLParserErrorDomain,
		@"unable to parse XML");
	    }
	  if (xdoc != NULL)
	    {
	      xmlFreeDoc(xdoc);
	    }
	  xmlFreeParserCtxt(ctxt);
	  return NO;
	}
      xmlFreeParserCtxt(ctxt);
      if (options & XML_PARSE_XINCLUDE)
	{
	  xmlXIncludeProcessFlags(xdoc, options);
	}
    }
  reader = [GSXMLLibxmlReader new];
  reader->documentClass = [document class];
  reader->preserveCDATA = (mask & NSXMLNodePreserveCDATA) ? YES : NO;
  [reader readDocument: xdoc into: document];
  if (html)
    {
      [document setDocumentContentKind: NSXMLDocumentXHTMLKind];
    }
  RELEASE(reader);
  xmlFreeDoc(xdoc);
  return YES;
}

+ (BOOL) readDTDData: (NSData*)data
	     options: (NSUInteger)mask
	     intoDTD: (NSXMLDTD*)dtd
	       error: (NSError**)error
{
  xmlDtdPtr		xdtd;
  GSXMLLibxmlReader	*reader;
  NSError		*failure = nil;
#if LIBXML_VERSION >= 21400
  xmlParserCtxtPtr	ctxt = xmlNewParserCtxt();
  xmlParserInputPtr	input;

  if (ctxt == NULL)
    {
      return NO;
    }
  xmlCtxtSetErrorHandler(ctxt, (xmlStructuredErrorFunc)quietStructuredError,
    NULL);
  xmlCtxtUseOptions(ctxt, XML_PARSE_NONET);
  input = xmlNewInputFromMemory(NULL, [data bytes], [data length], 0);
  xdtd = (input == NULL) ? NULL : xmlCtxtParseDtd(ctxt, input, NULL, NULL);
  if (xdtd == NULL)
    {
      failure = errorFrom(xmlCtxtGetLastError(ctxt), NSXMLParserErrorDomain,
	@"unable to parse DTD");
    }
  xmlFreeParserCtxt(ctxt);
#else
  xmlParserInputBufferPtr	input;
  xmlStructuredErrorFunc	handler = xmlStructuredError;
  void				*context = xmlStructuredErrorContext;

  input = xmlParserInputBufferCreateMem([data bytes], (int)[data length],
    XML_CHAR_ENCODING_NONE);
  if (input == NULL)
    {
      return NO;
    }
  xmlResetLastError();
  xmlSetStructuredErrorFunc(NULL, (xmlStructuredErrorFunc)quietStructuredError);
  xdtd = xmlIOParseDTD(NULL, input, XML_CHAR_ENCODING_NONE);
  xmlSetStructuredErrorFunc(context, handler);
  if (xdtd == NULL)
    {
      failure = errorFrom(xmlGetLastError(), NSXMLParserErrorDomain,
	@"unable to parse DTD");
    }
#endif
  if (xdtd == NULL)
    {
      if (error != NULL)
	{
	  *error = failure;
	}
      return NO;
    }
  reader = [GSXMLLibxmlReader new];
  [reader readDTD: xdtd into: dtd];
  [dtd setName: nil];
  RELEASE(reader);
  xmlFreeDtd(xdtd);
  return YES;
}

+ (NSXMLDTDNode*) DTDNodeWithXMLString: (NSString*)string
{
  NSXMLDTD	*dtd = AUTORELEASE([[NSXMLDTD alloc] init]);
  NSXMLDTDNode	*node;

  if (NO == [self readDTDData: [string dataUsingEncoding: NSUTF8StringEncoding]
		      options: 0
		      intoDTD: dtd
			error: NULL] || [dtd childCount] == 0)
    {
      return nil;
    }
  node = (NSXMLDTDNode*)[dtd childAtIndex: 0];
  RETAIN(node);
  [node detach];
  return AUTORELEASE(node);
}

+ (NSString*) XMLStringForNode: (NSXMLNode*)node options: (NSUInteger)options
{
  NSXMLNodeKind		kind = [node kind];
  GSXMLLibxmlCopy	*copy;
  xmlBufferPtr		buffer;
  xmlSaveCtxtPtr	ctxt;
  NSData		*data = nil;
  NSString		*result = nil;

  switch (kind)
    {
      case NSXMLInvalidKind:
	return @"";

      case NSXMLDocumentKind:
	{
	  NSString		*charset;
	  NSStringEncoding	enc = 0;

	  data = [self XMLDataForDocument: (NSXMLDocument*)node
				  options: options];
	  charset = [(NSXMLDocument*)node characterEncoding];
	  if (charset != nil)
	    {
	      enc = [GSMimeDocument encodingFromCharset: charset];
	    }
	  if (enc != 0)
	    {
	      result = [[NSString alloc] initWithData: data encoding: enc];
	    }
	  if (result == nil)
	    {
	      result = [[NSString alloc] initWithData: data
					     encoding: NSUTF8StringEncoding];
	    }
	  return AUTORELEASE(result);
	}

      case NSXMLDTDKind:
	data = declarationsData([node children], YES);
	break;

      case NSXMLElementDeclarationKind:
      case NSXMLAttributeDeclarationKind:
      case NSXMLEntityDeclarationKind:
      case NSXMLNotationDeclarationKind:
	data = declarationsData([NSArray arrayWithObject: node], NO);
	break;

      default:
	buffer = xmlBufferCreate();
	if (buffer == NULL)
	  {
	    return nil;
	  }
	copy = [[GSXMLLibxmlCopy alloc] initWithTop: node
					  forOutput: YES
					    options: options];
	ctxt = newSaveContext(buffer, "UTF-8", NO);
	if (ctxt != NULL && copy->topNode != NULL)
	  {
	    xmlSaveTree(ctxt, copy->topNode);
	  }
	if (ctxt != NULL)
	  {
	    xmlSaveClose(ctxt);
	  }
	RELEASE(copy);
	data = dataFromBuffer(buffer);
	xmlBufferFree(buffer);
	break;
    }
  result = AUTORELEASE([[NSString alloc] initWithData: data
					     encoding: NSUTF8StringEncoding]);
  if (kind == NSXMLAttributeKind || kind == NSXMLNamespaceKind)
    {
      result = [result stringByTrimmingCharactersInSet:
	[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
  return result;
}

/* Saves a text node with content through ctxt: escaped, or as it is when
 * raw (libxml2's "textnoenc" text, as XSLT's disable-output-escaping).
 */
static void
saveText(xmlSaveCtxtPtr ctxt, xmlDocPtr doc, NSString *content, BOOL raw)
{
  xmlNodePtr	t = xmlNewDocText(doc, xstr(content));

  if (t != NULL)
    {
      if (raw)
	{
	  t->name = xmlStringTextNoenc;
	}
      xmlSaveTree(ctxt, t);
      xmlFreeNode(t);
    }
}

/* The XML declaration, without the line break libxml2 ends it with.
 */
static NSData *
declarationData(NSXMLDocument *document, const char *encoding,
  NSStringEncoding enc)
{
  xmlDocPtr	d;
  xmlBufferPtr	buffer;
  xmlSaveCtxtPtr	ctxt;
  NSData	*result = nil;
  NSString	*version = [document _versionString];

  d = xmlNewDoc(xstr((version == nil) ? @"1.0" : version));
  buffer = xmlBufferCreate();
  if (d != NULL && buffer != NULL)
    {
      replaceString(&d->encoding, [document characterEncoding]);
      d->standalone = ([document _standaloneValue] == 1) ? 1 : -1;
      ctxt = newSaveContext(buffer, encoding, YES);
      if (ctxt != NULL)
	{
	  xmlSaveDoc(ctxt, d);
	  if (xmlSaveClose(ctxt) >= 0)
	    {
	      NSData	*newline = [@"\n" dataUsingEncoding: enc];

	      result = dataFromBuffer(buffer);
	      if ([newline length] > 0 && [result length] >= [newline length]
		&& [[result subdataWithRange:
		  NSMakeRange([result length] - [newline length],
		    [newline length])] isEqual: newline])
		{
		  result = [result subdataWithRange:
		    NSMakeRange(0, [result length] - [newline length])];
		}
	    }
	}
    }
  if (buffer != NULL)
    {
      xmlBufferFree(buffer);
    }
  if (d != NULL)
    {
      xmlFreeDoc(d);
    }
  return result;
}

+ (NSData*) XMLDataForDocument: (NSXMLDocument*)document
		       options: (NSUInteger)options
{
  NSString		*charset = [document characterEncoding];
  const char		*encoding = (charset == nil) ? NULL : [charset UTF8String];
  NSStringEncoding	enc = 0;
  BOOL			pretty = (options & NSXMLNodePrettyPrint) ? YES : NO;
  NSMutableData		*result;
  GSXMLLibxmlCopy	*copy;
  xmlBufferPtr		buffer;
  xmlSaveCtxtPtr	ctxt;
  BOOL			declaration;
  xmlNodePtr		cur;

  if (charset != nil)
    {
      enc = [GSMimeDocument encodingFromCharset: charset];
    }
  if (enc == 0)
    {
      enc = NSUTF8StringEncoding;
    }
  declaration = ([document _versionString] != nil
    || charset != nil || [document _standaloneValue] == 1) ? YES : NO;
  result = [NSMutableData data];
  if (declaration)
    {
      NSData	*d = declarationData(document, encoding, enc);

      if (d == nil)
	{
	  return nil;
	}
      [result appendData: d];
    }
  copy = [[GSXMLLibxmlCopy alloc] initWithTop: document
				    forOutput: YES
				      options: options];
  buffer = xmlBufferCreate();
  ctxt = (buffer == NULL) ? NULL
    : newSaveContext(buffer, (encoding == NULL) ? "UTF-8" : encoding, NO);
  if (ctxt == NULL)
    {
      RELEASE(copy);
      if (buffer != NULL)
	{
	  xmlBufferFree(buffer);
	}
      return nil;
    }
  if ([document DTD] != nil)
    {
      if (declaration)
	{
	  saveText(ctxt, copy->doc, @"\n", NO);
	}
      saveText(ctxt, copy->doc, doctypeString([document DTD]), YES);
      saveText(ctxt, copy->doc, @"\n", NO);
    }
  for (cur = copy->doc->children; cur != NULL; cur = cur->next)
    {
      if (cur->type == XML_DTD_NODE)
	{
	  continue;
	}
      if (pretty)
	{
	  saveText(ctxt, copy->doc, @"\n", NO);
	}
      xmlSaveTree(ctxt, cur);
    }
  if (xmlSaveClose(ctxt) >= 0)
    {
      [result appendData: dataFromBuffer(buffer)];
    }
  else
    {
      result = nil;
    }
  xmlBufferFree(buffer);
  RELEASE(copy);
  return result;
}

+ (NSArray*) objectsForXPath: (NSString*)xpath
		     context: (NSXMLNode*)node
		   constants: (NSDictionary*)constants
		   nodesOnly: (BOOL)nodesOnly
		       error: (NSError**)error
{
  NSXMLNode		*top = node;
  GSXMLLibxmlCopy	*copy;
  xmlXPathContextPtr	ctxt;
  xmlXPathObjectPtr	result;
  xmlNodePtr		contextNode;
  xmlNodePtr		root;
  NSMutableArray	*objects = nil;
  xmlNsPtr		ns;

  if (xpath == nil || [node kind] == NSXMLInvalidKind)
    {
      return nil;
    }
  while ([top parent] != nil)
    {
      top = [top parent];
    }
  copy = [[GSXMLLibxmlCopy alloc] initWithTop: top];
  contextNode = [copy libxmlNodeFor: node];
  if (contextNode == NULL && [node parent] != nil)
    {
      contextNode = [copy libxmlNodeFor: [node parent]];
    }
  if (contextNode == NULL)
    {
      contextNode = (xmlNodePtr)copy->doc;
    }
  ctxt = xmlXPathNewContext(copy->doc);
  if (ctxt == NULL)
    {
      RELEASE(copy);
      return nil;
    }
  ctxt->error = (xmlStructuredErrorFunc)quietStructuredError;
  ctxt->node = contextNode;

  root = xmlDocGetRootElement(copy->doc);
  if (root != NULL)
    {
      for (ns = root->nsDef; ns != NULL; ns = ns->next)
	{
	  if (ns->prefix != NULL)
	    {
	      xmlXPathRegisterNs(ctxt, ns->prefix, ns->href);
	    }
	}
    }
  if (contextNode->type == XML_ELEMENT_NODE)
    {
      xmlNodePtr	cur;

      for (cur = contextNode; cur != NULL && cur->type == XML_ELEMENT_NODE;
	cur = cur->parent)
	{
	  for (ns = cur->nsDef; ns != NULL; ns = ns->next)
	    {
	      if (ns->prefix != NULL
		&& xmlXPathNsLookup(ctxt, ns->prefix) == NULL)
		{
		  xmlXPathRegisterNs(ctxt, ns->prefix, ns->href);
		}
	    }
	}
    }

  if (constants != nil)
    {
      NSEnumerator	*keyEnum = [constants keyEnumerator];
      NSString		*key;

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
	      value = xmlXPathNewString(xstr(obj));
	    }
	  if (value != NULL)
	    {
	      xmlXPathRegisterVariable(ctxt, xstr(key), value);
	    }
	}
    }

  result = xmlXPathEval(xstr(xpath), ctxt);
  if (result == NULL)
    {
      if (error != NULL)
	{
	  *error = errorFrom(&ctxt->lastError, @"LibXMLErrorDomain",
	    [NSString stringWithFormat:
	      @"unable to evaluate xpath expression \"%@\"", xpath]);
	}
      xmlXPathFreeContext(ctxt);
      RELEASE(copy);
      return nil;
    }

  switch (result->type)
    {
      case XPATH_NODESET:
	{
	  xmlNodeSetPtr	set = result->nodesetval;
	  int		i;

	  objects = [NSMutableArray array];
	  for (i = 0; set != NULL && i < set->nodeNr; i++)
	    {
	      NSXMLNode	*found = [copy nodeFor: set->nodeTab[i]];

	      if (found != nil)
		{
		  [objects addObject: found];
		}
	    }
	}
	break;
      case XPATH_BOOLEAN:
	if (!nodesOnly)
	  {
	    objects = [NSMutableArray arrayWithObject:
	      [NSNumber numberWithBool: result->boolval ? YES : NO]];
	  }
	break;
      case XPATH_NUMBER:
	if (!nodesOnly)
	  {
	    objects = [NSMutableArray arrayWithObject:
	      [NSNumber numberWithDouble: result->floatval]];
	  }
	break;
      case XPATH_STRING:
	if (!nodesOnly)
	  {
	    objects = [NSMutableArray arrayWithObject:
	      str(result->stringval)];
	  }
	break;
      default:
	break;
    }

  xmlXPathFreeObject(result);
  xmlXPathFreeContext(ctxt);
  RELEASE(copy);
  return objects;
}

+ (NSString*) canonicalXMLStringForNode: (NSXMLNode*)node
			       comments: (BOOL)comments
{
#if defined(LIBXML_C14N_ENABLED)
  GSXMLLibxmlCopy	*copy;
  xmlChar		*out = NULL;
  int			length;
  NSString		*result = nil;

  if ([node kind] != NSXMLDocumentKind && [node kind] != NSXMLElementKind)
    {
      return nil;
    }
  copy = [[GSXMLLibxmlCopy alloc] initWithTop: node];
  length = xmlC14NDocDumpMemory(copy->doc, NULL, 0, NULL,
    comments ? 1 : 0, &out);
  if (length >= 0 && out != NULL)
    {
      result = AUTORELEASE([[NSString alloc] initWithBytes: out
						    length: length
						  encoding: NSUTF8StringEncoding]);
    }
  if (out != NULL)
    {
      xmlFree(out);
    }
  RELEASE(copy);
  return result;
#else
  return nil;
#endif
}

+ (id) objectByApplyingXSLT: (NSData*)xslt
		  arguments: (NSDictionary*)arguments
		 toDocument: (NSXMLDocument*)document
		      error: (NSError**)error
{
#ifdef HAVE_LIBXSLT
  xmlDocPtr		styleDoc;
  xsltStylesheetPtr	stylesheet;
  xmlDocPtr		resultDoc;
  GSXMLLibxmlCopy	*copy;
  const char		**params = NULL;
  id			result = nil;

  styleDoc = xmlReadMemory([xslt bytes], (int)[xslt length], NULL, NULL,
    XML_PARSE_NOERROR | XML_PARSE_NOWARNING | XML_PARSE_NONET);
  if (styleDoc == NULL)
    {
      if (error != NULL)
	{
	  *error = errorFrom(xmlGetLastError(), NSXMLParserErrorDomain,
	    @"unable to parse the stylesheet");
	}
      return nil;
    }
  stylesheet = xsltParseStylesheetDoc(styleDoc);
  if (stylesheet == NULL)
    {
      xmlFreeDoc(styleDoc);
      if (error != NULL)
	{
	  *error = errorFrom(xmlGetLastError(), NSXMLParserErrorDomain,
	    @"not a stylesheet");
	}
      return nil;
    }
  if ([arguments count] > 0)
    {
      NSEnumerator	*en = [arguments keyEnumerator];
      NSString		*key;
      NSUInteger	index = 0;

      params = NSZoneCalloc(NSDefaultMallocZone(),
	([arguments count] + 1) * 2, sizeof(char*));
      while ((key = [en nextObject]) != nil)
	{
	  params[index++] = [key UTF8String];
	  params[index++] = [[[arguments objectForKey: key] description]
	    UTF8String];
	}
    }
  copy = [[GSXMLLibxmlCopy alloc] initWithTop: document];
  resultDoc = xsltApplyStylesheet(stylesheet, copy->doc, params);
  RELEASE(copy);
  if (params != NULL)
    {
      NSZoneFree(NSDefaultMallocZone(), params);
    }
  if (resultDoc == NULL)
    {
      if (error != NULL)
	{
	  *error = errorFrom(xmlGetLastError(), NSXMLParserErrorDomain,
	    @"unable to apply the stylesheet");
	}
    }
  else if (xmlDocGetRootElement(resultDoc) != NULL)
    {
      GSXMLLibxmlReader	*reader = [GSXMLLibxmlReader new];
      NSXMLDocument	*d;

      d = [[[document class] alloc] initWithKind: NSXMLDocumentKind options: 0];
      reader->documentClass = [document class];
      [reader readDocument: resultDoc into: d];
      RELEASE(reader);
      result = AUTORELEASE(d);
    }
  else
    {
      xmlChar	*buf = NULL;
      int	length = 0;

      xsltSaveResultToString(&buf, &length, resultDoc, stylesheet);
      result = [NSData dataWithBytes: buf length: length];
      if (buf != NULL)
	{
	  xmlFree(buf);
	}
    }
  if (resultDoc != NULL)
    {
      xmlFreeDoc(resultDoc);
    }
  xsltFreeStylesheet(stylesheet);
  return result;
#else
  if (error != NULL)
    {
      *error = [NSError errorWithDomain: NSXMLParserErrorDomain
				   code: 0
			       userInfo: [NSDictionary
	dictionaryWithObject: @"built without libxslt"
		      forKey: NSLocalizedDescriptionKey]];
    }
  return nil;
#endif
}

+ (BOOL) validateDocument: (NSXMLDocument*)document
		    error: (NSError**)error
{
  GSXMLLibxmlCopy	*copy;
  xmlValidCtxtPtr	ctxt = xmlNewValidCtxt();
  BOOL			valid;

  if (ctxt == NULL)
    {
      return NO;
    }
  ctxt->error = quietValidityMessage;
  ctxt->warning = quietValidityMessage;
  copy = [[GSXMLLibxmlCopy alloc] initWithTop: document];
  xmlResetLastError();
  valid = xmlValidateDocument(ctxt, copy->doc) ? YES : NO;
  if (!valid && error != NULL)
    {
      *error = errorFrom(xmlGetLastError(), NSXMLParserErrorDomain,
	@"the document is not valid");
    }
  RELEASE(copy);
  xmlFreeValidCtxt(ctxt);
  return valid;
}

@end

#else	/* HAVE_LIBXML */

static NSError *
unsupported(void)
{
  return [NSError errorWithDomain: NSXMLParserErrorDomain
			     code: 0
			 userInfo: [NSDictionary
    dictionaryWithObject: @"built without libxml2"
		  forKey: NSLocalizedDescriptionKey]];
}

@implementation GSXMLLibxml

+ (BOOL) readData: (NSData*)data
	  options: (NSUInteger)mask
     intoDocument: (NSXMLDocument*)document
	    error: (NSError**)error
{
  if (error != NULL)
    {
      *error = unsupported();
    }
  return NO;
}

+ (BOOL) readDTDData: (NSData*)data
	     options: (NSUInteger)mask
	     intoDTD: (NSXMLDTD*)dtd
	       error: (NSError**)error
{
  if (error != NULL)
    {
      *error = unsupported();
    }
  return NO;
}

+ (NSXMLDTDNode*) DTDNodeWithXMLString: (NSString*)string
{
  return nil;
}

+ (NSString*) XMLStringForNode: (NSXMLNode*)node options: (NSUInteger)options
{
  return nil;
}

+ (NSData*) XMLDataForDocument: (NSXMLDocument*)document
		       options: (NSUInteger)options
{
  return nil;
}

+ (NSArray*) objectsForXPath: (NSString*)xpath
		     context: (NSXMLNode*)node
		   constants: (NSDictionary*)constants
		   nodesOnly: (BOOL)nodesOnly
		       error: (NSError**)error
{
  if (error != NULL)
    {
      *error = unsupported();
    }
  return nil;
}

+ (NSString*) canonicalXMLStringForNode: (NSXMLNode*)node
			       comments: (BOOL)comments
{
  return nil;
}

+ (id) objectByApplyingXSLT: (NSData*)xslt
		  arguments: (NSDictionary*)arguments
		 toDocument: (NSXMLDocument*)document
		      error: (NSError**)error
{
  if (error != NULL)
    {
      *error = unsupported();
    }
  return nil;
}

+ (BOOL) validateDocument: (NSXMLDocument*)document
		    error: (NSError**)error
{
  if (error != NULL)
    {
      *error = unsupported();
    }
  return NO;
}

@end

#endif	/* HAVE_LIBXML */
