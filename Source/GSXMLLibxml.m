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
#import "Foundation/NSError.h"
#import "Foundation/NSMapTable.h"
#import "Foundation/NSValue.h"
#import "Foundation/NSXMLParser.h"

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

  if (text == nil)
    {
      text = @"";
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
  NSXMLNode	*top;
  NSMapTable	*nodes;
}
- (id) initWithTop: (NSXMLNode*)aNode;
- (xmlNodePtr) libxmlNodeFor: (NSXMLNode*)aNode;
- (NSXMLNode*) nodeFor: (xmlNodePtr)aNode;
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
	  if (node == top && [node parent] != nil)
	    {
	      NSXMLNode	*above;

	      for (above = [node parent]; [above kind] == NSXMLElementKind;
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
	  if (uri != nil)
	    {
	      xmlSetNs(x, namespaceFor(doc, x, [element prefix], uri, NO));
	    }
	  else if ([[element prefix] length] > 0)
	    {
	      xmlNodeSetName(x, xstr([element name]));
	    }
	  e = [[element attributes] objectEnumerator];
	  while ((n = [e nextObject]) != nil)
	    {
	      NSString	*aURI = [n URI];
	      xmlAttrPtr	a;

	      if (aURI != nil)
		{
		  a = xmlNewNsProp(x,
		    namespaceFor(doc, x, [n prefix], aURI, YES),
		    xstr([n localName]), xstr([n stringValue]));
		}
	      else
		{
		  a = xmlNewProp(x, xstr([n name]), xstr([n stringValue]));
		}
	      if (a != NULL)
		{
		  a->_private = n;
		  NSMapInsert(nodes, n, a);
		}
	    }
	  e = [[element children] objectEnumerator];
	  while ((n = [e nextObject]) != nil)
	    {
	      [self copyNode: n into: x];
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
	x = xmlNewDocPI(doc, xstr([node name]), xstr(value));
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

- (id) initWithTop: (NSXMLNode*)aNode
{
  if ((self = [super init]) != nil)
    {
      top = aNode;
      nodes = NSCreateMapTable(NSNonOwnedPointerMapKeyCallBacks,
	NSNonOwnedPointerMapValueCallBacks, 0);
      doc = xmlNewDoc((const xmlChar*)"1.0");
      doc->_private = aNode;
      if ([aNode kind] == NSXMLDocumentKind)
	{
	  NSEnumerator	*e = [[aNode children] objectEnumerator];
	  NSXMLNode	*n;

	  NSMapInsert(nodes, aNode, doc);
	  while ((n = [e nextObject]) != nil)
	    {
	      [self copyNode: n into: (xmlNodePtr)doc];
	    }
	}
      else
	{
	  [self copyNode: aNode into: (xmlNodePtr)doc];
	}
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
	|| (0 == (options & XML_PARSE_RECOVER) && !ctxt->wellFormed))
	{
	  if (error != NULL)
	    {
	      *error = errorFrom(&ctxt->lastError, NSXMLParserErrorDomain,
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
  NSMutableData		*wrapped;
  xmlParserCtxtPtr	ctxt;
  xmlDocPtr		xdoc;
  GSXMLLibxmlReader	*reader;

  wrapped = [NSMutableData dataWithBytes: "<!DOCTYPE x [\n" length: 14];
  [wrapped appendData: data];
  [wrapped appendBytes: "\n]><x/>" length: 7];
  ctxt = xmlNewParserCtxt();
  if (ctxt == NULL)
    {
      return NO;
    }
  xdoc = xmlCtxtReadMemory(ctxt, [wrapped bytes], (int)[wrapped length],
    NULL, NULL, XML_PARSE_NOERROR | XML_PARSE_NOWARNING | XML_PARSE_NONET);
  if (xdoc == NULL || !ctxt->wellFormed || xdoc->intSubset == NULL)
    {
      if (error != NULL)
	{
	  *error = errorFrom(&ctxt->lastError, NSXMLParserErrorDomain,
	    @"unable to parse DTD");
	}
      if (xdoc != NULL)
	{
	  xmlFreeDoc(xdoc);
	}
      xmlFreeParserCtxt(ctxt);
      return NO;
    }
  xmlFreeParserCtxt(ctxt);
  reader = [GSXMLLibxmlReader new];
  reader->doc = xdoc;
  [reader readDTD: xdoc->intSubset into: dtd];
  [dtd setName: nil];
  RELEASE(reader);
  xmlFreeDoc(xdoc);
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
  NSData		*data = [[document XMLString]
    dataUsingEncoding: NSUTF8StringEncoding];
  xmlParserCtxtPtr	ctxt = xmlNewParserCtxt();
  xmlDocPtr		xdoc;
  BOOL			valid;

  if (ctxt == NULL)
    {
      return NO;
    }
  xdoc = xmlCtxtReadMemory(ctxt, [data bytes], (int)[data length],
    [[document URI] UTF8String], "UTF-8",
    XML_PARSE_NOERROR | XML_PARSE_NOWARNING | XML_PARSE_DTDLOAD
    | XML_PARSE_DTDVALID | XML_PARSE_NONET);
  valid = (xdoc != NULL && ctxt->wellFormed && ctxt->valid) ? YES : NO;
  if (!valid && error != NULL)
    {
      *error = errorFrom(&ctxt->lastError, NSXMLParserErrorDomain,
	@"the document is not valid");
    }
  if (xdoc != NULL)
    {
      xmlFreeDoc(xdoc);
    }
  xmlFreeParserCtxt(ctxt);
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
