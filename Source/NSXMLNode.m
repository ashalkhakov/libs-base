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

static inline void
gsUpdateNsDoc(xmlNsPtr ns, xmlDocPtr doc)
{
#if LIBXML_VERSION < 21300
  ns->context = doc;
#else
  (void)ns;
  (void)doc;
#endif
}

static BOOL nodeHasURI(xmlNodePtr node);

void
cleanup_namespaces(xmlNodePtr node, xmlNsPtr ns)
{
  if ((node == NULL) || (ns == NULL))
    return;

  if ((node->type == XML_ATTRIBUTE_NODE)
    || (node->type == XML_ELEMENT_NODE))
    {
      xmlNsPtr ns1 = node->ns;
      xmlNsPtr placeholders = NULL;

      // Drop the href-less declaration adoption left for this prefix
      if (node->type == XML_ELEMENT_NODE)
        {
          xmlNsPtr *link = &node->nsDef;

          while (*link != NULL)
            {
              xmlNsPtr cur = *link;

              if (cur != ns && cur->href == NULL
                && xmlStrcmp(cur->prefix, ns->prefix) == 0)
                {
                  *link = cur->next;
                  cur->next = placeholders;
                  placeholders = cur;
                }
              else
                {
                  link = &cur->next;
                }
            }
        }

      // Either both the same or one NULL and the other the same
      if (ns1 != NULL && ns1 != ns)
	{
	  BOOL	equalPrefix;

	  equalPrefix = (xmlStrcmp(ns1->prefix, ns->prefix) == 0) ? YES : NO;

	  if (equalPrefix && NO == nodeHasURI(node)
	    && ((ns1->href == NULL)
	      || (xmlStrcmp(ns1->href, ns->href) == 0)))
	    {
	      xmlSetNs(node, ns);
	    }
	}
 
      cleanup_namespaces(node->children, ns);
      if (node->type == XML_ELEMENT_NODE)
        {
          cleanup_namespaces((xmlNodePtr)node->properties, ns);
        }
      if (placeholders != NULL)
        {
          xmlFreeNsList(placeholders);
        }
    }
  cleanup_namespaces(node->next, ns);
}

static BOOL
nodeHasURI(xmlNodePtr node)
{
  NSXMLNode	*o = (node == NULL) ? nil : (NSXMLNode*)node->_private;

  return (o != nil && GSIVar(o, hasURI)) ? YES : NO;
}

static BOOL
samePrefix(const xmlChar *a, const xmlChar *b)
{
  if (a != NULL && *a == 0)
    {
      a = NULL;
    }
  if (b != NULL && *b == 0)
    {
      b = NULL;
    }
  return xmlStrEqual(a, b) ? YES : NO;
}

xmlNsPtr
GSXMLPlaceholderNs(xmlDocPtr doc, const xmlChar *prefix, const xmlChar *href)
{
  xmlNsPtr	ns;

  if (prefix != NULL && *prefix == 0)
    {
      prefix = NULL;
    }
  for (ns = doc->oldNs; ns != NULL; ns = ns->next)
    {
      if (xmlStrEqual(ns->prefix, prefix) && xmlStrEqual(ns->href, href))
	{
	  return ns;
	}
    }
  ns = xmlNewNs(NULL, href, prefix);
  if (ns != NULL)
    {
      ns->next = doc->oldNs->next;
      doc->oldNs->next = ns;
    }
  return ns;
}

xmlNsPtr
GSXMLDeclaredNs(xmlNodePtr node, const xmlChar *prefix)
{
  for (; node != NULL && node->type == XML_ELEMENT_NODE; node = node->parent)
    {
      xmlNsPtr	cur;

      for (cur = node->nsDef; cur != NULL; cur = cur->next)
	{
	  if (cur->href != NULL && samePrefix(cur->prefix, prefix))
	    {
	      return cur;
	    }
	}
    }
  return NULL;
}

xmlNsPtr
GSXMLScopeNs(xmlNodePtr node, const xmlChar *prefix)
{
  if (node == NULL)
    {
      return NULL;
    }
  if (xmlStrEqual(prefix, (const xmlChar *)"xml"))
    {
      return xmlSearchNs(node->doc, node, prefix);
    }
  if (node->type == XML_ATTRIBUTE_NODE)
    {
      node = node->parent;
    }
  return GSXMLDeclaredNs(node, prefix);
}

void
GSXMLBindWaiting(xmlNodePtr node, xmlNsPtr ns)
{
  xmlNodePtr	child;

  for (child = node->children; child != NULL; child = child->next)
    {
      xmlNsPtr	cur;
      xmlAttrPtr	attr;
      BOOL	redeclared = NO;

      if (child->type != XML_ELEMENT_NODE)
	{
	  continue;
	}
      for (cur = child->nsDef; cur != NULL; cur = cur->next)
	{
	  if (samePrefix(cur->prefix, ns->prefix))
	    {
	      redeclared = YES;
	    }
	}
      if (redeclared)
	{
	  continue;
	}
      if (NO == nodeHasURI(child)
	&& ((child->ns == NULL && ns->prefix == NULL)
	  || (child->ns != NULL && child->ns->href == NULL
	    && samePrefix(child->ns->prefix, ns->prefix))))
	{
	  child->ns = ns;
	}
      for (attr = child->properties; attr != NULL; attr = attr->next)
	{
	  if (attr->ns != NULL && attr->ns->href == NULL
	    && samePrefix(attr->ns->prefix, ns->prefix)
	    && NO == nodeHasURI((xmlNodePtr)attr))
	    {
	      attr->ns = ns;
	    }
	}
      GSXMLBindWaiting(child, ns);
    }
}

/* Move one string of a node to the document the node is joining.
 * A parser interns short strings in the dictionary of the document it builds
 * and allocates the rest, so a string reached from a node is owned either by
 * that dictionary or by the node itself.  Replacing an allocated one without
 * freeing it loses it, and freeing one the dictionary owns would free it
 * twice, so which it is has to be asked.
 */
static const xmlChar *
adoptString(const xmlChar *str, xmlDocPtr oldDoc, xmlDocPtr doc, int mode)
{
  int	owned;

  if (str == NULL)
    {
      return NULL;
    }
  owned = (oldDoc != NULL && oldDoc->dict != NULL)
    ? xmlDictOwns(oldDoc->dict, str) : 0;

  if (mode == 1)
    {
      const xmlChar *adopted = xmlDictLookup(doc->dict, str, -1);

      if (0 == owned && adopted != str)
        {
          xmlFree((xmlChar *)str);
        }
      return adopted;
    }
  if (mode == 2 && owned)
    {
      /* The dictionary of the old document is about to go, and the new
       * document has none to put the string in. */
      return xmlStrdup(str);
    }
  return str;
}

/* Recursively set document pointer for a node tree.
 * This is needed when we can't use xmlDOMWrapAdoptNode due to bugs.
 * Also handles string adoption from old dictionary to new dictionary.
 */
static void
setTreeDoc(xmlNodePtr node, xmlDocPtr doc)
{
  xmlDocPtr	oldDoc;
  int 		adoptStr;

  if (node == NULL || node->doc == doc)
    return;
  
  oldDoc = node->doc;
  adoptStr = 0;
  
  /* Only adopt strings if both docs exist and have different dicts */
  if (oldDoc != NULL && doc != NULL
    && oldDoc->dict != NULL && doc->dict != NULL
    && oldDoc->dict != doc->dict)
    {
      adoptStr = 1;
    }
  /* If new doc has no dict but old doc has dict, need to copy strings out */
  else if (oldDoc != NULL && oldDoc->dict != NULL
    && doc != NULL && doc->dict == NULL)
    {
      adoptStr = 2; /* Special mode: copy strings out of dict */
    }
  
  node->doc = doc;
  
  /* Adopt or copy strings based on mode */
  if (node->type == XML_TEXT_NODE)
    {
      node->content
	= (xmlChar *)adoptString(node->content, oldDoc, doc, adoptStr);
    }

  if (node->type == XML_ATTRIBUTE_NODE)
    {
      node->name = adoptString(node->name, oldDoc, doc, adoptStr);
    }

  if (node->type == XML_COMMENT_NODE
    || node->type == XML_CDATA_SECTION_NODE
    || node->type == XML_PI_NODE)
    {
      node->content
        = (xmlChar *)adoptString(node->content, oldDoc, doc, adoptStr);
      if (node->type == XML_PI_NODE)
        {
          node->name = adoptString(node->name, oldDoc, doc, adoptStr);
        }
    }

  if (node->type == XML_ELEMENT_NODE)
    {
      xmlAttrPtr attr;
      xmlNsPtr ns;
      
      /* Adopt or copy element name */
      node->name = adoptString(node->name, oldDoc, doc, adoptStr);

      /* Update attributes */
      for (attr = node->properties; attr != NULL; attr = attr->next)
        {
          attr->doc = doc;

          /* Adopt or copy attribute name */
          attr->name = adoptString(attr->name, oldDoc, doc, adoptStr);

          /* Recursively handle attribute value nodes */
          if (attr->children)
            setTreeDoc(attr->children, doc);
        }
      
      /* Update namespace declarations */
      for (ns = node->nsDef; ns != NULL; ns = ns->next)
        {
          gsUpdateNsDoc(ns, doc);
          
          ns->href = adoptString(ns->href, oldDoc, doc, adoptStr);
          ns->prefix = adoptString(ns->prefix, oldDoc, doc, adoptStr);
        }
    }
  
  /* Update children recursively */
  if (node->children)
    setTreeDoc(node->children, doc);
    
  /* Update siblings */
  if (node->next)
    setTreeDoc(node->next, doc);
}

BOOL
ensure_oldNs(xmlNodePtr node)
{
  BOOL	newDoc = NO;

  if (node->doc == NULL)
    {
      xmlDocPtr		tmp = xmlNewDoc((xmlChar *)"1.0");
      xmlNodePtr	top = node;

      while (top->parent != NULL)
        {
          top = top->parent;
        }
      xmlSetTreeDoc(top, tmp);
      if (top->_private != NULL)
        {
          GSIVar((NSXMLNode*)top->_private, detached) = tmp;
        }
      newDoc = (top == node) ? YES : NO;
    }
  if (node->doc->oldNs == NULL)
    {
      xmlNsPtr ns = (xmlNsPtr) xmlMalloc(sizeof(xmlNs));
      memset(ns, 0, sizeof(xmlNs));
      ns->type = XML_LOCAL_NAMESPACE;
      ns->href = xmlStrdup(XML_XML_NAMESPACE);
      ns->prefix = xmlStrdup((const xmlChar *)"xml");
      node->doc->oldNs = ns;
    }
  return newDoc;
}

/* Whether ns is declared on node, or on an element above it.
 */
static BOOL
ns_declared_above(xmlNodePtr node, xmlNsPtr ns)
{
  if (node != NULL && node->type == XML_ATTRIBUTE_NODE)
    {
      node = node->parent;
    }
  for (; node != NULL && node->type == XML_ELEMENT_NODE; node = node->parent)
    {
      xmlNsPtr cur;

      for (cur = node->nsDef; cur != NULL; cur = cur->next)
        {
          if (cur == ns)
            {
              return YES;
            }
        }
    }
  return NO;
}

/* Bind each node of a tree taken out of its document to a placeholder of
 * the tree's new document, where its namespace was declared outside the
 * tree: inserted again, the placeholder is resolved where it goes.
 */
static void
keep_outside_ns(xmlNodePtr top, xmlNodePtr node, BOOL siblings)
{
  while (node != NULL)
    {
      if ((node->type == XML_ELEMENT_NODE || node->type == XML_ATTRIBUTE_NODE)
        && node->ns != NULL && !ns_declared_above(node, node->ns))
        {
          xmlNsPtr      ns;

          ensure_oldNs(top);
          for (ns = top->doc->oldNs; ns != NULL; ns = ns->next)
            {
              if (xmlStrEqual(ns->prefix, node->ns->prefix)
                && xmlStrEqual(ns->href, node->ns->href))
                {
                  break;
                }
            }
          if (ns == NULL)
            {
              ns = xmlNewNs(NULL, node->ns->href, node->ns->prefix);
              ns->next = top->doc->oldNs->next;
              top->doc->oldNs->next = ns;
            }
          node->ns = ns;
        }
      if (node->type == XML_ELEMENT_NODE)
        {
          keep_outside_ns(top, (xmlNodePtr)node->properties, YES);
          keep_outside_ns(top, node->children, YES);
        }
      node = siblings ? node->next : NULL;
    }
}

static BOOL
is_placeholder(xmlNsPtr ns, xmlDocPtr from, xmlDocPtr to)
{
  xmlNsPtr	cur;

  if (ns == NULL || xmlStrEqual(ns->href, XML_XML_NAMESPACE))
    {
      return NO;
    }
  for (cur = (from == NULL) ? NULL : from->oldNs; cur != NULL; cur = cur->next)
    {
      if (cur == ns)
        {
          return YES;
        }
    }
  for (cur = (to == NULL) ? NULL : to->oldNs; cur != NULL; cur = cur->next)
    {
      if (cur == ns)
        {
          return YES;
        }
    }
  return NO;
}

static void
hide_placeholder_nodes(xmlNodePtr node, NSMutableArray *hidden,
  xmlDocPtr from, xmlDocPtr to, BOOL siblings)
{
  while (node != NULL)
    {
      if (node->type == XML_ELEMENT_NODE || node->type == XML_ATTRIBUTE_NODE)
        {
          if (is_placeholder(node->ns, from, to))
            {
              [hidden addObject: [NSValue valueWithPointer: node]];
              [hidden addObject: [NSValue valueWithPointer: node->ns]];
              node->ns = NULL;
            }
          if (node->type == XML_ELEMENT_NODE)
            {
              hide_placeholder_nodes((xmlNodePtr)node->properties, hidden,
                from, to, YES);
              hide_placeholder_nodes(node->children, hidden, from, to, YES);
            }
        }
      node = siblings ? node->next : NULL;
    }
}

static void
copy_placeholders(xmlNodePtr from, xmlNodePtr to, xmlDocPtr fromDoc,
  BOOL siblings)
{
  while (from != NULL && to != NULL)
    {
      if (from->type == XML_ELEMENT_NODE || from->type == XML_ATTRIBUTE_NODE)
        {
          if (is_placeholder(from->ns, fromDoc, NULL))
            {
              NSXMLNode	*o = (NSXMLNode*)from->_private;

              ensure_oldNs(to);
              to->ns = GSXMLPlaceholderNs(to->doc, from->ns->prefix,
                from->ns->href);
              if (o != nil && GSIVar(o, hasURI))
                {
                  GSIVar([NSXMLNode _objectForNode: to], hasURI) = YES;
                }
            }
          else if (from->ns == NULL && to->ns == NULL)
            {
              NSXMLNode	*o = (NSXMLNode*)from->_private;

              if (o != nil && GSIVar(o, hasURI))
                {
                  GSIVar([NSXMLNode _objectForNode: to], hasURI) = YES;
                }
            }
          if (from->type == XML_ELEMENT_NODE)
            {
              copy_placeholders((xmlNodePtr)from->properties,
                (xmlNodePtr)to->properties, fromDoc, YES);
              copy_placeholders(from->children, to->children, fromDoc, YES);
            }
        }
      if (NO == siblings)
        {
          break;
        }
      from = from->next;
      to = to->next;
    }
}

static void
keep_placeholder(xmlDocPtr from, xmlNsPtr ns, xmlDocPtr to)
{
  xmlNsPtr	*link = &from->oldNs;

  if (from == to)
    {
      return;
    }
  while (*link != NULL && *link != ns)
    {
      link = &(*link)->next;
    }
  if (*link == NULL)
    {
      return;
    }
  *link = ns->next;
  ns->next = NULL;
  link = &to->oldNs;
  while (*link != NULL)
    {
      link = &(*link)->next;
    }
  *link = ns;
}

void
GSXMLKeepPlaceholders(xmlNodePtr node, xmlDocPtr from, xmlDocPtr to,
  BOOL siblings)
{
  while (node != NULL && from != NULL && to != NULL && from != to)
    {
      if (node->type == XML_ELEMENT_NODE || node->type == XML_ATTRIBUTE_NODE)
        {
          if (node->ns != NULL)
            {
              keep_placeholder(from, node->ns, to);
            }
          if (node->type == XML_ELEMENT_NODE)
            {
              GSXMLKeepPlaceholders((xmlNodePtr)node->properties, from, to,
                YES);
              GSXMLKeepPlaceholders(node->children, from, to, YES);
            }
        }
      node = siblings ? node->next : NULL;
    }
}

#if LIBXML_VERSION >= 20620 && LIBXML_VERSION < 21200
static BOOL
ns_in_scope(xmlNodePtr node, xmlNsPtr ns)
{
  for (; node != NULL && node->type == XML_ELEMENT_NODE; node = node->parent)
    {
      xmlNsPtr cur;

      for (cur = node->nsDef; cur != NULL; cur = cur->next)
        {
          if (xmlStrEqual(cur->prefix, ns->prefix)
            || xmlStrEqual(cur->href, ns->href))
            {
              return YES;
            }
        }
    }
  return NO;
}

static void
rebind_ns(xmlNodePtr node, xmlNsPtr from, xmlNsPtr to, BOOL siblings)
{
  while (node != NULL)
    {
      if (node->type == XML_ELEMENT_NODE || node->type == XML_ATTRIBUTE_NODE)
        {
          if (node->ns == from)
            {
              node->ns = to;
            }
          if (node->type == XML_ELEMENT_NODE)
            {
              rebind_ns((xmlNodePtr)node->properties, from, to, YES);
            }
          rebind_ns(node->children, from, to, YES);
        }
      node = siblings ? node->next : NULL;
    }
}

/* Declare on parent a copy of each of its document's placeholders that
 * nothing in scope there binds, and return how many it declared.
 */
static NSUInteger
declare_placeholders(xmlNodePtr parent)
{
  NSUInteger    count = 0;
  xmlNsPtr      ns;

  if (parent->type != XML_ELEMENT_NODE)
    {
      return 0;
    }
  for (ns = parent->doc->oldNs; ns != NULL; ns = ns->next)
    {
      if (ns->href != NULL && !xmlStrEqual(ns->href, XML_XML_NAMESPACE)
        && !ns_in_scope(parent, ns))
        {
          xmlNsPtr      copy = xmlNewNs(NULL, ns->href, ns->prefix);

          copy->next = parent->nsDef;
          parent->nsDef = copy;
          count++;
        }
    }
  return count;
}



/* Remove the copies declare_placeholders() made, pointing the nodes of
 * child that adoption bound to one back at its placeholder.
 */
static void
unbind_placeholders(xmlNodePtr parent, NSUInteger count, xmlNodePtr child)
{
  while (count-- > 0)
    {
      xmlNsPtr  copy = parent->nsDef;
      xmlNsPtr  ns = parent->doc->oldNs;

      while (!xmlStrEqual(ns->href, copy->href)
        || !xmlStrEqual(ns->prefix, copy->prefix))
        {
          ns = ns->next;
        }
      parent->nsDef = copy->next;
      rebind_ns(child, copy, ns, NO);
      copy->next = NULL;
      xmlFreeNs(copy);
    }
}
#endif

#if LIBXML_VERSION >= 21200
/* Recursively update document pointers without calling xmlSetTreeDoc
 * to avoid automatic text node merging in libxml2 2.12.0+.
 * This function manually updates doc pointers for the entire subtree.
 */
static void
updateTreeDocManually(xmlNodePtr node, xmlDocPtr doc)
{
  if (node == NULL || node->doc == doc)
    {
      return;
    }
  
  node->doc = doc;
  
  /* CRITICAL: Ensure text nodes have unique name pointers!
   * libxml2 merges text nodes when node->name pointers match.
   * Allocate a unique copy of "text" for each text node to prevent merging.
   */
  if (node->type == XML_TEXT_NODE && node->name != NULL)
    {
      /* Check if name is from a dictionary (shared pointer) */
      node->name = xmlStrdup((const xmlChar*)"text");
    }
  
  /* Handle different node types */
  switch (node->type)
    {
      case XML_ELEMENT_NODE:
        {
          /* Update attributes */
          xmlAttrPtr	attr = node->properties;
          xmlNsPtr	ns;

          while (attr != NULL)
            {
              attr->doc = doc;
              /* Update attribute value nodes */
              if (attr->children != NULL)
                {
                  xmlNodePtr attrChild = attr->children;
                  while (attrChild != NULL)
                    {
                      attrChild->doc = doc;
                      attrChild = attrChild->next;
                    }
                }
              attr = attr->next;
            }
          
          /* Update namespace declarations */
          ns = node->nsDef;
          while (ns != NULL)
            {
	      gsUpdateNsDoc(ns, doc);
              ns = ns->next;
            }
          
          /* Recursively update children */
          if (node->children != NULL)
            {
              xmlNodePtr child = node->children;
              while (child != NULL)
                {
                  updateTreeDocManually(child, doc);
                  child = child->next;
                }
            }
        }
        break;
        
      case XML_ATTRIBUTE_NODE:
        {
          xmlAttrPtr attr = (xmlAttrPtr)node;
          if (attr->children != NULL)
            {
              xmlNodePtr attrChild = attr->children;
              while (attrChild != NULL)
                {
                  updateTreeDocManually(attrChild, doc);
                  attrChild = attrChild->next;
                }
            }
        }
        break;
        
      case XML_TEXT_NODE:
      case XML_CDATA_SECTION_NODE:
      case XML_COMMENT_NODE:
      case XML_PI_NODE:
        /* Simple nodes with no children - doc already updated above */
        break;
        
      default:
        /* For other node types, recursively process children if any */
        if (node->children != NULL)
          {
            xmlNodePtr child = node->children;
            while (child != NULL)
              {
                updateTreeDocManually(child, doc);
                child = child->next;
              }
          }
        break;
    }
}
#endif

static int
countAttributes(xmlNodePtr node)
{
  int count = 0;
  xmlAttrPtr attr = node->properties;

  while (attr) 
    {
      count++;
      attr = attr->next;
    }

  return count;
}

static BOOL
isEqualAttr(const xmlAttrPtr attrA, const xmlAttrPtr attrB)
{
  xmlChar	*contentA;
  xmlChar	*contentB;
  const xmlChar	*nameA;
  const xmlChar	*nameB;

  /* what has to be the same for two attributes to be equal --
   * just their values??
   */
  if (attrB == attrA)
    {
      return YES;
    }

  if (attrA == NULL || attrB == NULL)
    {
      return NO;
    }

  nameA = attrA->name;
  nameB = attrB->name;

  if (xmlStrcmp(nameA, nameB) == 0)
    {
      // get the content...
      contentA = xmlNodeGetContent((const xmlNodePtr)attrA);
      contentB = xmlNodeGetContent((const xmlNodePtr)attrB);

      if (xmlStrcmp(contentA, contentB) == 0)
	{
          xmlFree(contentA);
          xmlFree(contentB);
	  return YES;
	}
      xmlFree(contentA);
      xmlFree(contentB);
      return NO;
    }
  
  return NO;
}

static xmlAttrPtr
findAttrWithName(xmlNodePtr node, const xmlChar* targetName)
{
  xmlAttrPtr attr = node->properties;

  // find an attr in node with the given name, and return it, else NULL
  while ((attr != NULL) && xmlStrcmp(attr->name, targetName) != 0) 
    {
      attr = attr->next;
    }

  return attr;
}

static BOOL
isEqualAttributes(xmlNodePtr nodeA, xmlNodePtr nodeB)
{
  xmlAttrPtr attrA = NULL;

  if (countAttributes(nodeA) != countAttributes(nodeB))
    return NO;
  
  attrA = nodeA->properties;
  while (attrA)
    {
      xmlAttrPtr attrB = findAttrWithName(nodeB, attrA->name);
      if (!isEqualAttr(attrA, attrB))
	{
	  return NO;
	}
      attrA = attrA->next;
    }

  return YES;
}

static BOOL
isEqualNode(xmlNodePtr nodeA, xmlNodePtr nodeB)
{
  if (nodeA == nodeB)
    return YES;

  if (nodeA->type != nodeB->type)
    return NO;
  
  if (nodeA->type == XML_NAMESPACE_DECL) 
    {
      xmlNsPtr nsA = (xmlNsPtr)nodeA;
      xmlNsPtr nsB = (xmlNsPtr)nodeB;
      
      if (xmlStrcmp(nsA->href, nsB->href) != 0)
	{
	  return NO;
	}
      if (xmlStrcmp(nsA->prefix, nsB->prefix) != 0)
	{
	  return NO;
	}
      
      return YES;
    }

  if (xmlStrcmp(nodeA->name, nodeB->name) != 0)
    return NO;
  
  if (nodeA->type == XML_ELEMENT_NODE) 
    {
      xmlChar *contentA = NULL;
      xmlChar *contentB = NULL;

      if (!isEqualAttributes(nodeA, nodeB))
	{
	  return NO;
	}

      // Get the value of any text node underneath the current element.
      contentA = xmlNodeGetContent((const xmlNodePtr)nodeA);
      contentB = xmlNodeGetContent((const xmlNodePtr)nodeB);
      if (xmlStrcmp(contentA, contentB) != 0)
	{
          xmlFree(contentA);
          xmlFree(contentB);
	  return NO;
	}
      xmlFree(contentA);
      xmlFree(contentB);
    }
  if (1) 
    {
      xmlChar *contentA = NULL;
      xmlChar *contentB = NULL;

      // FIXME: Handle more node types
      if (!isEqualAttributes(nodeA, nodeB))
	{
	  return NO;
	}

      // Get the value of any text node underneath the current element.
      contentA = xmlNodeGetContent((const xmlNodePtr)nodeA);
      contentB = xmlNodeGetContent((const xmlNodePtr)nodeB);
      if (xmlStrcmp(contentA, contentB) != 0)
	{
          xmlFree(contentA);
          xmlFree(contentB);
	  return NO;
	}
      xmlFree(contentA);
      xmlFree(contentB);
    }
  
  return YES;
}

static BOOL
isEqualTree(xmlNodePtr nodeA, xmlNodePtr nodeB)
{
  xmlNodePtr childA;
  xmlNodePtr childB;

  if (nodeA == nodeB)
    {
      return YES;
    }
  
  if (nodeA == NULL || nodeB == NULL)
    {
      return NO;
    }
  
  if (!isEqualNode(nodeA, nodeB))
    {
      return NO;
    }
  
  if (nodeA->type == XML_NAMESPACE_DECL) 
    {
      return YES;
    }

  // Check children
  childA = nodeA->children;
  childB = nodeB->children;
  while (isEqualTree(childA, childB))
    {
      if (childA == NULL)
        {
          return YES;
        }
      else
        {
          childA = childA->next;
          childB = childB->next;
        }
    }
  
  return NO;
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

static xmlChar *
dupString(const xmlChar *s)
{
  return (s == NULL) ? NULL : xmlStrdup(s);
}

static void
freeString(const xmlChar *s, xmlDocPtr doc)
{
  if (s != NULL
    && (doc == NULL || doc->dict == NULL || !xmlDictOwns(doc->dict, s)))
    {
      xmlFree((xmlChar *)s);
    }
}

static BOOL
isParameterEntity(xmlEntityPtr e)
{
  return (e->etype == XML_INTERNAL_PARAMETER_ENTITY
    || e->etype == XML_EXTERNAL_PARAMETER_ENTITY) ? YES : NO;
}

static void
quietDeclarationError(void *userData, xmlErrorPtr error)
{
}

static void
unlinkDeclaration(xmlNodePtr n)
{
  xmlNodePtr	p = n->parent;

  if (p != NULL)
    {
      if (p->children == n)
	{
	  p->children = n->next;
	}
      if (p->last == n)
	{
	  p->last = n->prev;
	}
    }
  if (n->prev != NULL)
    {
      n->prev->next = n->next;
    }
  if (n->next != NULL)
    {
      n->next->prev = n->prev;
    }
  n->parent = NULL;
  n->prev = NULL;
  n->next = NULL;
}

static void
linkDeclaration(xmlNodePtr n, xmlDtdPtr dtd, xmlNodePtr before)
{
  n->parent = (xmlNodePtr)dtd;
  n->doc = dtd->doc;
  if (before == NULL)
    {
      n->prev = dtd->last;
      n->next = NULL;
      if (dtd->last != NULL)
	{
	  dtd->last->next = n;
	}
      else
	{
	  dtd->children = n;
	}
      dtd->last = n;
    }
  else
    {
      n->next = before;
      n->prev = before->prev;
      if (before->prev != NULL)
	{
	  before->prev->next = n;
	}
      else
	{
	  dtd->children = n;
	}
      before->prev = n;
    }
}

static xmlHashTablePtr
tableOf(xmlDtdPtr dtd, xmlNodePtr n, BOOL create)
{
  void		**slot;
  xmlDictPtr	dict = (dtd->doc == NULL) ? NULL : dtd->doc->dict;

  switch (n->type)
    {
      case XML_ELEMENT_DECL:
	slot = &dtd->elements;
	break;
      case XML_ATTRIBUTE_DECL:
	slot = &dtd->attributes;
	break;
      case XML_ENTITY_DECL:
	slot = isParameterEntity((xmlEntityPtr)n) ? &dtd->pentities
	  : &dtd->entities;
	break;
      case XML_NOTATION_NODE:
	slot = &dtd->notations;
	break;
      default:
	return NULL;
    }
  if (*slot == NULL && create)
    {
      *slot = xmlHashCreateDict(0, dict);
    }
  return (xmlHashTablePtr)*slot;
}

static BOOL
isHashed(xmlDtdPtr dtd, xmlNodePtr n)
{
  xmlHashTablePtr	table = tableOf(dtd, n, NO);

  if (table == NULL)
    {
      return NO;
    }
  switch (n->type)
    {
      case XML_ELEMENT_DECL:
	return xmlHashLookup2(table, n->name,
	  ((xmlElementPtr)n)->prefix) == (void*)n ? YES : NO;
      case XML_ATTRIBUTE_DECL:
	return xmlHashLookup3(table, n->name, ((xmlAttributePtr)n)->prefix,
	  ((xmlAttributePtr)n)->elem) == (void*)n ? YES : NO;
      case XML_ENTITY_DECL:
	return xmlHashLookup(table, n->name) == (void*)n ? YES : NO;
      default:
	return NO;
    }
}

static void
freeTableEntry(xmlNodePtr n)
{
  xmlHashTablePtr	table = xmlHashCreate(1);

  xmlHashAddEntry(table, (const xmlChar *)"x", n);
  switch (n->type)
    {
      case XML_ELEMENT_DECL:
	xmlFreeElementTable(table);
	break;
      case XML_ATTRIBUTE_DECL:
	xmlFreeAttributeTable(table);
	break;
      case XML_ENTITY_DECL:
	xmlFreeEntitiesTable(table);
	break;
      default:
	xmlFreeNotationTable(table);
	break;
    }
}

static void
freeNotationNode(xmlNodePtr n)
{
  xmlEntityPtr	e = (xmlEntityPtr)n;

  freeString(e->name, e->doc);
  freeString(e->ExternalID, e->doc);
  freeString(e->SystemID, e->doc);
  xmlFree(e);
}

static void
unhashDeclaration(xmlDtdPtr dtd, xmlNodePtr n)
{
  xmlHashTablePtr	table;

  if (n->type == XML_NOTATION_NODE)
    {
      xmlNotationPtr	notation;

      table = tableOf(dtd, n, NO);
      notation = (table == NULL) ? NULL
	: (xmlNotationPtr)xmlHashLookup(table, n->name);
      if (notation != NULL)
	{
	  xmlHashRemoveEntry(table, n->name, NULL);
	  freeTableEntry((xmlNodePtr)notation);
	}
      return;
    }
  if (NO == isHashed(dtd, n))
    {
      return;
    }
  table = tableOf(dtd, n, NO);
  switch (n->type)
    {
      case XML_ELEMENT_DECL:
	xmlHashRemoveEntry2(table, n->name, ((xmlElementPtr)n)->prefix, NULL);
	break;
      case XML_ATTRIBUTE_DECL:
	{
	  xmlAttributePtr	a = (xmlAttributePtr)n;
	  xmlElementPtr		owner = xmlGetDtdElementDesc(dtd, a->elem);

	  xmlHashRemoveEntry3(table, a->name, a->prefix, a->elem, NULL);
	  if (owner != NULL)
	    {
	      xmlAttributePtr	*link = &owner->attributes;

	      while (*link != NULL)
		{
		  if (*link == a)
		    {
		      *link = a->nexth;
		      break;
		    }
		  link = &(*link)->nexth;
		}
	    }
	  a->nexth = NULL;
	}
	break;
      default:
	xmlHashRemoveEntry(table, n->name, NULL);
	break;
    }
}

static void
hashDeclaration(xmlDtdPtr dtd, xmlNodePtr n)
{
  xmlHashTablePtr	table = tableOf(dtd, n, YES);

  if (table == NULL)
    {
      return;
    }
  switch (n->type)
    {
      case XML_ELEMENT_DECL:
	{
	  xmlElementPtr	e = (xmlElementPtr)n;
	  xmlElementPtr	old = xmlHashLookup2(table, e->name, e->prefix);

	  if (old != NULL && old->parent == NULL
	    && old->etype == XML_ELEMENT_TYPE_UNDEFINED)
	    {
	      e->attributes = old->attributes;
	      old->attributes = NULL;
	      xmlHashRemoveEntry2(table, e->name, e->prefix, NULL);
	      freeTableEntry((xmlNodePtr)old);
	      old = NULL;
	    }
	  if (old == NULL)
	    {
	      xmlHashAddEntry2(table, e->name, e->prefix, e);
	    }
	}
	break;
      case XML_ATTRIBUTE_DECL:
	{
	  xmlAttributePtr	a = (xmlAttributePtr)n;

	  if (xmlHashLookup3(table, a->name, a->prefix, a->elem) == NULL
	    && xmlHashAddEntry3(table, a->name, a->prefix, a->elem, a) == 0)
	    {
	      xmlElementPtr	owner = xmlGetDtdElementDesc(dtd, a->elem);

	      if (owner != NULL)
		{
		  a->nexth = owner->attributes;
		  owner->attributes = a;
		}
	    }
	}
	break;
      case XML_ENTITY_DECL:
	if (xmlHashLookup(table, n->name) == NULL)
	  {
	    xmlHashAddEntry(table, n->name, n);
	  }
	break;
      case XML_NOTATION_NODE:
	{
	  xmlEntityPtr	e = (xmlEntityPtr)n;

	  if ((e->ExternalID != NULL || e->SystemID != NULL)
	    && xmlHashLookup(table, n->name) == NULL)
	    {
	      xmlStructuredErrorFunc	handler = xmlStructuredError;
	      void			*context = xmlStructuredErrorContext;

	      xmlSetStructuredErrorFunc(NULL,
		(xmlStructuredErrorFunc)quietDeclarationError);
	      xmlAddNotationDecl(NULL, dtd, e->name, e->ExternalID,
		e->SystemID);
	      xmlSetStructuredErrorFunc(context, handler);
	    }
	}
	break;
      default:
	break;
    }
}

static xmlElementContentPtr
copyContent(xmlElementContentPtr c, xmlElementContentPtr parent)
{
  xmlElementContentPtr	r;

  if (c == NULL)
    {
      return NULL;
    }
  r = xmlNewDocElementContent(NULL,
    (c->type == XML_ELEMENT_CONTENT_ELEMENT) ? c->name : NULL, c->type);
  if (r == NULL)
    {
      return NULL;
    }
  r->ocur = c->ocur;
  r->prefix = dupString(c->prefix);
  r->parent = parent;
  r->c1 = copyContent(c->c1, r);
  r->c2 = copyContent(c->c2, r);
  return r;
}

static xmlNodePtr
newDeclaration(xmlElementType type, const xmlChar *name)
{
  size_t	size;
  xmlNodePtr	n;

  switch (type)
    {
      case XML_ELEMENT_DECL:
	size = sizeof(xmlElement);
	break;
      case XML_ATTRIBUTE_DECL:
	size = sizeof(xmlAttribute);
	break;
      default:
	size = sizeof(xmlEntity);
	break;
    }
  n = (xmlNodePtr)xmlMalloc(size);
  memset(n, 0, size);
  n->type = type;
  n->name = xmlStrdup((name == NULL) ? (const xmlChar *)"" : name);
  return n;
}

static xmlNodePtr
copyDeclaration(xmlNodePtr src, xmlDocPtr doc)
{
  xmlNodePtr	n;

  switch (src->type)
    {
      case XML_ELEMENT_DECL:
	{
	  xmlElementPtr	s = (xmlElementPtr)src;
	  xmlElementPtr	e;

	  n = newDeclaration(XML_ELEMENT_DECL, s->name);
	  e = (xmlElementPtr)n;
	  e->prefix = dupString(s->prefix);
	  e->etype = s->etype;
	  e->content = copyContent(s->content, NULL);
	}
	break;
      case XML_ATTRIBUTE_DECL:
	{
	  xmlAttributePtr	s = (xmlAttributePtr)src;
	  xmlAttributePtr	a;

	  n = newDeclaration(XML_ATTRIBUTE_DECL, s->name);
	  a = (xmlAttributePtr)n;
	  a->prefix = dupString(s->prefix);
	  a->elem = dupString(s->elem);
	  a->atype = s->atype;
	  a->def = s->def;
	  a->defaultValue = dupString(s->defaultValue);
	  a->tree = (s->tree == NULL) ? NULL : xmlCopyEnumeration(s->tree);
	}
	break;
      case XML_ENTITY_DECL:
      case XML_NOTATION_NODE:
	{
	  xmlEntityPtr	s = (xmlEntityPtr)src;
	  xmlEntityPtr	e;

	  n = newDeclaration(src->type, s->name);
	  e = (xmlEntityPtr)n;
	  e->ExternalID = dupString(s->ExternalID);
	  e->SystemID = dupString(s->SystemID);
	  if (src->type == XML_ENTITY_DECL)
	    {
	      e->etype = s->etype;
	      e->content = dupString(s->content);
	      e->length = (s->content == NULL) ? 0 : xmlStrlen(s->content);
	      e->orig = dupString(s->orig);
	      e->URI = dupString(s->URI);
	    }
	}
	break;
      default:
	n = xmlDocCopyNode(src, doc, 1);
	break;
    }
  if (n != NULL)
    {
      n->doc = doc;
    }
  return n;
}

xmlNodePtr
GSXMLAddDeclaration(xmlNodePtr src, xmlDtdPtr dtd, xmlNodePtr before)
{
  xmlNodePtr	n = copyDeclaration(src, dtd->doc);

  if (n != NULL)
    {
      linkDeclaration(n, dtd, before);
      hashDeclaration(dtd, n);
    }
  return n;
}

static xmlNodePtr
addNotation(xmlDtdPtr dtd, xmlNotationPtr notation)
{
  xmlEntityPtr	e;

  e = (xmlEntityPtr)newDeclaration(XML_NOTATION_NODE, notation->name);
  e->ExternalID = dupString(notation->PublicID);
  e->SystemID = dupString(notation->SystemID);
  linkDeclaration((xmlNodePtr)e, dtd, NULL);
  return (xmlNodePtr)e;
}

static void
addNotationNode(void *payload, void *data, const xmlChar *name)
{
  xmlDtdPtr	dtd = (xmlDtdPtr)data;

  hashDeclaration(dtd, addNotation(dtd, (xmlNotationPtr)payload));
}

void
GSXMLAddNotationNodes(xmlDtdPtr dtd, xmlDtdPtr from)
{
  if (from->notations != NULL)
    {
      xmlHashScan((xmlHashTablePtr)from->notations,
	(xmlHashScanner)addNotationNode, dtd);
    }
}

void
GSXMLRemoveDeclaration(xmlNodePtr n)
{
  xmlNodePtr	p = n->parent;

  if (p != NULL && p->type == XML_DTD_NODE)
    {
      unhashDeclaration((xmlDtdPtr)p, n);
    }
  unlinkDeclaration(n);
  n->_private = NULL;
  switch (n->type)
    {
      case XML_ELEMENT_DECL:
      case XML_ATTRIBUTE_DECL:
      case XML_ENTITY_DECL:
	freeTableEntry(n);
	break;
      case XML_NOTATION_NODE:
	freeNotationNode(n);
	break;
      default:
	xmlFreeNode(n);
	break;
    }
}

static void
freeUnhashed(xmlDtdPtr dtd)
{
  xmlNodePtr	cur;
  xmlNodePtr	next;

  if (dtd == NULL)
    {
      return;
    }
  for (cur = dtd->children; cur != NULL; cur = next)
    {
      next = cur->next;
      if (cur->type == XML_NOTATION_NODE)
	{
	  unlinkDeclaration(cur);
	  freeNotationNode(cur);
	}
      else if ((cur->type == XML_ELEMENT_DECL
	|| cur->type == XML_ATTRIBUTE_DECL || cur->type == XML_ENTITY_DECL)
	&& NO == isHashed(dtd, cur))
	{
	  unlinkDeclaration(cur);
	  freeTableEntry(cur);
	}
    }
}

static xmlDtdPtr
unhashedParent(xmlNodePtr n)
{
  xmlDtdPtr	dtd = NULL;

  if (n->parent != NULL && n->parent->type == XML_DTD_NODE)
    {
      dtd = (xmlDtdPtr)n->parent;
      unhashDeclaration(dtd, n);
    }
  return dtd;
}

void
GSXMLSetDeclarationType(xmlNodePtr n, int type)
{
  xmlDtdPtr	dtd = unhashedParent(n);

  switch (n->type)
    {
      case XML_ELEMENT_DECL:
	((xmlElementPtr)n)->etype = (xmlElementTypeVal)type;
	break;
      case XML_ATTRIBUTE_DECL:
	((xmlAttributePtr)n)->atype = (xmlAttributeType)type;
	break;
      case XML_ENTITY_DECL:
	((xmlEntityPtr)n)->etype = (xmlEntityType)type;
	break;
      default:
	break;
    }
  if (dtd != NULL)
    {
      hashDeclaration(dtd, n);
    }
}

void
GSXMLSetDeclarationField(xmlNodePtr n, const xmlChar **field, NSString *value)
{
  xmlDtdPtr	dtd = unhashedParent(n);

  freeString(*field, n->doc);
  *field = (value == nil) ? NULL : XMLStringCopy(value);
  if (dtd != NULL)
    {
      hashDeclaration(dtd, n);
    }
}

void
GSXMLFreeDocument(xmlDocPtr doc)
{
  freeUnhashed(doc->intSubset);
  if (doc->extSubset != doc->intSubset)
    {
      freeUnhashed(doc->extSubset);
    }
  xmlFreeDoc(doc);
}

void
GSXMLFreeDTD(xmlDtdPtr dtd)
{
  if (dtd->doc != NULL && dtd->doc->intSubset == dtd)
    {
      dtd->doc->intSubset = NULL;
    }
  if (dtd->doc != NULL && dtd->doc->extSubset == dtd)
    {
      dtd->doc->extSubset = NULL;
    }
  xmlUnlinkNode((xmlNodePtr)dtd);
  freeUnhashed(dtd);
  xmlFreeDtd(dtd);
}

xmlDocPtr
GSXMLNewHolder(const xmlChar *name, const xmlChar *publicID,
  const xmlChar *systemID)
{
  xmlDocPtr	doc = xmlNewDoc((const xmlChar *)"1.0");
  xmlDtdPtr	dtd = xmlCreateIntSubset(doc, name, publicID, systemID);

  doc->children = NULL;
  doc->last = NULL;
  dtd->parent = NULL;
  dtd->prev = NULL;
  dtd->next = NULL;
  return doc;
}

static BOOL
isDeclaration(xmlNodePtr n)
{
  return (n->type == XML_ELEMENT_DECL || n->type == XML_ATTRIBUTE_DECL
    || n->type == XML_ENTITY_DECL || n->type == XML_NOTATION_NODE)
    ? YES : NO;
}

static BOOL
isHolderDTD(xmlNodePtr p)
{
  return (p != NULL && p->type == XML_DTD_NODE && p->_private == NULL
    && p->parent == NULL) ? YES : NO;
}

xmlDtdPtr
GSXMLParseDTD(NSData *data)
{
  xmlParserInputBufferPtr	input;
  xmlStructuredErrorFunc	handler = xmlStructuredError;
  void				*context = xmlStructuredErrorContext;
  xmlDtdPtr			dtd;

  input = xmlParserInputBufferCreateMem([data bytes], (int)[data length],
    XML_CHAR_ENCODING_NONE);
  if (input == NULL)
    {
      return NULL;
    }
  xmlResetLastError();
  xmlSetStructuredErrorFunc(NULL,
    (xmlStructuredErrorFunc)quietDeclarationError);
  dtd = xmlIOParseDTD(NULL, input, XML_CHAR_ENCODING_NONE);
  xmlSetStructuredErrorFunc(context, handler);
  return dtd;
}

void
GSXMLCopyDeclarations(xmlDtdPtr from, xmlDtdPtr to)
{
  xmlNodePtr	cur;

  for (cur = from->children; cur != NULL; cur = cur->next)
    {
      if (cur->type == XML_ELEMENT_DECL || cur->type == XML_ATTRIBUTE_DECL
	|| cur->type == XML_ENTITY_DECL || cur->type == XML_NOTATION_NODE
	|| cur->type == XML_COMMENT_NODE || cur->type == XML_PI_NODE)
	{
	  GSXMLAddDeclaration(cur, to, NULL);
	}
    }
}

static NSString *
declarationValue(xmlNodePtr n)
{
  if (n->type == XML_ELEMENT_DECL)
    {
      xmlElementPtr	e = (xmlElementPtr)n;
      char		buf[5000];

      switch (e->etype)
	{
	  case XML_ELEMENT_TYPE_EMPTY:
	    return @"EMPTY";
	  case XML_ELEMENT_TYPE_ANY:
	    return @"ANY";
	  case XML_ELEMENT_TYPE_MIXED:
	  case XML_ELEMENT_TYPE_ELEMENT:
	    buf[0] = 0;
	    if (e->content != NULL)
	      {
		xmlSnprintfElementContent(buf, sizeof(buf), e->content, 1);
	      }
	    return [NSString stringWithUTF8String: buf];
	  default:
	    return @"";
	}
    }
  if (n->type == XML_ENTITY_DECL)
    {
      xmlEntityPtr	e = (xmlEntityPtr)n;

      if (e->SystemID == NULL && e->content != NULL
	&& e->etype != XML_EXTERNAL_GENERAL_UNPARSED_ENTITY)
	{
	  return StringFromXMLStringPtr(e->content);
	}
    }
  return @"";
}

static void
setDeclarationValue(xmlNodePtr n, NSString *value)
{
  if (n->type == XML_ENTITY_DECL)
    {
      xmlEntityPtr	e = (xmlEntityPtr)n;

      freeString(e->content, e->doc);
      freeString(e->orig, e->doc);
      e->orig = NULL;
      e->content = (value == nil) ? NULL : XMLStringCopy(value);
      e->length = (e->content == NULL) ? 0 : xmlStrlen(e->content);
    }
  else if (n->type == XML_ELEMENT_DECL && [value length] > 0)
    {
      xmlElementPtr	e = (xmlElementPtr)n;
      xmlBufferPtr	b = xmlBufferCreate();
      xmlTextWriterPtr	w = (b == NULL) ? NULL : xmlNewTextWriterMemory(b, 0);
      xmlDtdPtr		parsed = NULL;
      xmlNodePtr	cur;

      if (w != NULL)
	{
	  xmlTextWriterWriteDTDElement(w, (*e->name == 0)
	    ? (const xmlChar *)"x" : e->name, XMLSTRING(value));
	  xmlFreeTextWriter(w);
	  parsed = GSXMLParseDTD([NSData dataWithBytes: xmlBufferContent(b)
						length: xmlBufferLength(b)]);
	}
      if (b != NULL)
	{
	  xmlBufferFree(b);
	}
      for (cur = (parsed == NULL) ? NULL : parsed->children; cur != NULL;
	cur = cur->next)
	{
	  if (cur->type == XML_ELEMENT_DECL)
	    {
	      xmlElementPtr	p = (xmlElementPtr)cur;

	      xmlFreeDocElementContent(e->doc, e->content);
	      e->content = copyContent(p->content, NULL);
	      e->etype = p->etype;
	      break;
	    }
	}
      if (parsed != NULL)
	{
	  xmlFreeDtd(parsed);
	}
    }
}

static void
setDeclarationName(xmlNodePtr n, NSString *name)
{
  xmlDtdPtr	dtd = NULL;
  const xmlChar	*s = XMLSTRING((name == nil) ? @"" : name);

  if (n->parent != NULL && n->parent->type == XML_DTD_NODE)
    {
      dtd = (xmlDtdPtr)n->parent;
      unhashDeclaration(dtd, n);
    }
  freeString(n->name, n->doc);
  if (n->type == XML_ELEMENT_DECL || n->type == XML_ATTRIBUTE_DECL)
    {
      const xmlChar	**prefixField;
      xmlChar		*prefix = NULL;
      xmlChar		*local = xmlSplitQName2(s, &prefix);

      prefixField = (n->type == XML_ELEMENT_DECL)
	? &((xmlElementPtr)n)->prefix : &((xmlAttributePtr)n)->prefix;
      freeString(*prefixField, n->doc);
      *prefixField = prefix;
      n->name = (local == NULL) ? xmlStrdup(s) : local;
    }
  else
    {
      n->name = xmlStrdup(s);
    }
  if (dtd != NULL)
    {
      hashDeclaration(dtd, n);
    }
}

NSString *
GSXMLDeclarationString(xmlNodePtr declaration)
{
  xmlBufferPtr	buffer;
  NSString	*result = nil;

  if (declaration->type == XML_NOTATION_NODE)
    {
      xmlEntityPtr	e = (xmlEntityPtr)declaration;
      xmlBufferPtr	b = xmlBufferCreate();
      xmlTextWriterPtr	w = (b == NULL) ? NULL : xmlNewTextWriterMemory(b, 0);
      NSString		*s = nil;

      if (w != NULL)
	{
	  xmlTextWriterWriteDTDNotation(w, e->name, e->ExternalID,
	    (e->ExternalID == NULL && e->SystemID == NULL)
	    ? (const xmlChar *)"" : e->SystemID);
	  xmlFreeTextWriter(w);
	  s = StringFromXMLString(xmlBufferContent(b), xmlBufferLength(b));
	}
      if (b != NULL)
	{
	  xmlBufferFree(b);
	}
      return s;
    }
  buffer = xmlBufferCreate();
  if (buffer == NULL)
    {
      return nil;
    }
  if (xmlNodeDump(buffer, declaration->doc, declaration, 0, 0) >= 0)
    {
      result = StringFromXMLString(xmlBufferContent(buffer),
	xmlBufferLength(buffer));
      result = [result stringByTrimmingCharactersInSet:
	[NSCharacterSet whitespaceAndNewlineCharacterSet]];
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
              if (node->parent && NO == isHolderDTD(node->parent))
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
  /* this private method provides the common insertion
   * implementation used by NSXMLElement and NSXMLDocument
   */
  
  // Get all of the nodes...
  xmlNodePtr parentNode = internal->node.node; // we are the parent
  xmlNodePtr childNode = (xmlNodePtr)[child _node];
  xmlNodePtr curNode = [self _childNodeAtIndex: index];
  BOOL mergeTextNodes = NO; // is there a defined option for this?

  if (childNode->type == XML_NAMESPACE_DECL)
    {
      // FIXME
      return;
    }
  else 
    {
      xmlDocPtr tmp = childNode->doc;

      if (tmp)
        {
          // Try to resolve half defined namespaces
          xmlNsPtr ns;
          xmlNsPtr last = NULL;
#if LIBXML_VERSION >= 21200
          BOOL willUseManualLinking;
#endif

	  if (ensure_oldNs(parentNode))
	    {
	      internal->detached = parentNode->doc;
	    }

          ns = tmp->oldNs;
          while (ns != NULL)
            {
              BOOL resolved = NO;

              if (ns->href == NULL)
                {
                  xmlNsPtr ns1;

                  ns1 = GSXMLScopeNs(parentNode, ns->prefix);
                  if (ns1 != NULL)
                    {
                      cleanup_namespaces(childNode, ns1);
                      resolved = YES;
                    }
                }
              else
                {
                  xmlNsPtr ns1;

                  /* Bound to the same namespace declared where it goes. */
                  ns1 = GSXMLScopeNs(parentNode, ns->prefix);
                  if (ns1 != NULL && xmlStrEqual(ns1->href, ns->href))
                    {
                      cleanup_namespaces(childNode, ns1);
                      resolved = YES;
                    }
                }
              /*
              else if (ns->prefix == NULL)
                {
                  xmlNsPtr ns1;

                  ns1
                    = xmlSearchNsByHref(parentNode->doc, parentNode, ns->href);
                  if (ns1 != NULL)
                    {
                      cleanup_namespaces(childNode, ns1);
                      resolved = YES;
                    }
                }
              */
              if (!resolved)
                {
                  xmlNsPtr cur = ns;
                  xmlNsPtr oldNs1;
                  xmlNsPtr same = NULL;

                  // Need to transfer the namespace to the new tree
                  // Unlink in old
                  if (last == NULL)
                    {
                      tmp->oldNs = tmp->oldNs->next;
                    }
                  else
                    {
                      last->next = ns->next;
                    }

                  ns = ns->next;
                  cur->next = NULL;

                  if (cur->href == NULL)
                    {
                      for (oldNs1 = parentNode->doc->oldNs; oldNs1 != NULL;
                        oldNs1 = oldNs1->next)
                        {
                          if (oldNs1->href == NULL
                            && xmlStrcmp(oldNs1->prefix, cur->prefix) == 0)
                            {
                              same = oldNs1;
                              break;
                            }
                        }
                    }
                  if (same != NULL)
                    {
                      // One unresolved prefix, not one per node using it
                      cleanup_namespaces(childNode, same);
                      xmlFreeNs(cur);
                    }
                  else
                    {
                      // Insert in new
                      oldNs1 = parentNode->doc->oldNs;
                      while (oldNs1)
                        {
                          if (oldNs1->next == NULL)
                            {
                              oldNs1->next = cur;
                              break;
                            }
                          oldNs1 = oldNs1->next;
                        }
                    }
                }
              else
                {
                  last = ns;
                  ns = ns->next;
                }
            }

#if LIBXML_VERSION >= 21200
          /* Determine if we'll use manual linking to avoid text node merging
	   */
          willUseManualLinking = !mergeTextNodes 
            && (childNode->type == XML_TEXT_NODE
	      || parentNode->type == XML_TEXT_NODE);

          /* In libxml2 2.12.0+, we skip doc adoption here if we'll do manual
           * linking later, as that will handle doc updates without merging.
           */
          if (!willUseManualLinking)
            {
              updateTreeDocManually(childNode, parentNode->doc);
            }
#elif LIBXML_VERSION >= 20620
          {
            NSUInteger		count = declare_placeholders(parentNode);
            NSMutableArray	*hidden = [NSMutableArray array];
            NSUInteger		i;

            hide_placeholder_nodes(childNode, hidden, tmp,
              parentNode->doc, NO);
            xmlDOMWrapAdoptNode(NULL, childNode->doc, childNode,
                                parentNode->doc, parentNode, 0);
            unbind_placeholders(parentNode, count, childNode);
            for (i = 0; i < [hidden count]; i += 2)
              {
                xmlNodePtr	n = [[hidden objectAtIndex: i] pointerValue];

                n->ns = [[hidden objectAtIndex: i + 1] pointerValue];
                keep_placeholder(tmp, n->ns, parentNode->doc);
              }
          }
#else
          xmlSetTreeDoc(childNode, parentNode->doc);
#endif
          GSXMLKeepPlaceholders(childNode, tmp, parentNode->doc, NO);
	  if (tmp == GSIVar(child, detached))
	    {
	      GSIVar(child, detached) = 0;
	    }
          xmlFreeDoc(tmp);
        }
    }

  if (mergeTextNodes
    || ((childNode->type != XML_TEXT_NODE)
      && (parentNode->type != XML_TEXT_NODE)))
    {
      // this uses the built-in libxml functions which merge adjacent text nodes
      xmlNodePtr addedNode = NULL;

      if (curNode == NULL)
        {
          addedNode = xmlAddChild(parentNode, childNode);
        }
      else
        {
          addedNode = xmlAddPrevSibling(curNode, childNode);
        }
      if (addedNode != childNode)
        {
          if (addedNode != NULL)
            {
              // The node was freed while merging
              [child _invalidate];
            }
          // Don't add as subnode
          return;
        }
    }
  else
    {
      /* here we avoid merging adjacent text nodes by linking
       * the new node in "by hand"
       */
      
#if LIBXML_VERSION >= 21200
      /* In libxml2 2.12.0+, xmlSetTreeDoc triggers automatic text node
       * merging internally. Update doc BEFORE setting parent to avoid
       * triggering normalization.
       */
      if (childNode->doc != parentNode->doc)
        {
          updateTreeDocManually(childNode, parentNode->doc);
        }
      
      /* CRITICAL: Even if docs match, text nodes need unique name pointers!
       * libxml2 merges text nodes when node->name pointers are identical.
       * Allocate a unique "text" string for each text node.
       */
      if (childNode->type == XML_TEXT_NODE && childNode->name != NULL)
        {
          childNode->name = xmlStrdup((const xmlChar*)"text");
        }
      
      /* Set parent first - this is the original behavior and important for
       * older libxml2 versions if xmlSetTreeDoc needs to be called.
       */
      childNode->parent = parentNode;
#else
      childNode->parent = parentNode;
      xmlSetTreeDoc(childNode, parentNode->doc);
#endif

      if (curNode)
	{
	  // insert childNode before an existing node curNode
	  xmlNodePtr prevNode = curNode->prev;
	  curNode->prev = childNode;
	  childNode->next = curNode;
	  if (prevNode)
	    {
	      childNode->prev = prevNode;
	      prevNode->next = childNode;
	    }
	  else
	    {
	      /* in this case, this is the new "first child",
	       * so update our parent to point to it
	       */
	      parentNode->children = childNode;
	    }
	}
      else
	{
	  // not inserting before an existing node... add as new "last child"
	  xmlNodePtr formerLastChild = parentNode->last;
	  if (formerLastChild)
	    {
	      formerLastChild->next = childNode;
	      childNode->prev = formerLastChild;
	      parentNode->last = childNode;
	    }
	  else
	    {
	      // no former children -- this is the first
	      parentNode->children = childNode;
	      parentNode->last = childNode;
	    }
	}
    }

  if (childNode->type == XML_ELEMENT_NODE
    && parentNode->type == XML_ELEMENT_NODE
    && NO == GSIVar(child, hasURI)
    && (childNode->ns == NULL || childNode->ns->href == NULL))
    {
      const xmlChar	*prefix = (childNode->ns == NULL)
	? NULL : childNode->ns->prefix;
      const xmlChar	*uri = NULL;
      xmlNsPtr		cur;

      for (cur = childNode->nsDef; cur != NULL; cur = cur->next)
	{
	  if (cur->href != NULL && samePrefix(cur->prefix, prefix))
	    {
	      break;
	    }
	}
      if (cur == NULL)
	{
	  if (parentNode->ns != NULL && parentNode->ns->href != NULL
	    && samePrefix(parentNode->ns->prefix, prefix))
	    {
	      uri = parentNode->ns->href;
	    }
	  if (uri == NULL)
	    {
	      cur = GSXMLDeclaredNs(parentNode, prefix);
	      if (cur != NULL && *cur->href != 0)
		{
		  uri = cur->href;
		}
	    }
	  if (uri != NULL)
	    {
	      ensure_oldNs(parentNode);
	      childNode->ns = GSXMLPlaceholderNs(parentNode->doc, prefix, uri);
	      GSIVar(child, hasURI) = YES;
	    }
	}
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
clearPrivatePointers(xmlNodePtr aNode)
{
  if (!aNode)
    return;

  if (aNode->type == XML_NAMESPACE_DECL)
    {
      xmlNsPtr ns = (xmlNsPtr)aNode;

      ns->_private = NULL;
      clearPrivatePointers((xmlNodePtr)(ns->next));
      return;
    }

  aNode->_private = NULL;
  clearPrivatePointers(aNode->children);
  clearPrivatePointers(aNode->next);
  if (aNode->type == XML_ELEMENT_NODE)
    {
      clearPrivatePointers((xmlNodePtr)(aNode->properties));
      clearPrivatePointers((xmlNodePtr)(aNode->nsDef));
    }
  if (aNode->type == XML_ELEMENT_DECL)
    {
      xmlElementPtr elem = (xmlElementPtr)aNode;
      clearPrivatePointers((xmlNodePtr)(elem->attributes));
    }
  if (aNode->type == XML_DOCUMENT_NODE)
    {
      xmlDocPtr doc = (xmlDocPtr)aNode;
      clearPrivatePointers((xmlNodePtr)(doc->intSubset));
    }
  // FIXME: Handle more node types
}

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
      NSXMLNode	*topObject = [NSXMLNode _objectForNode: top];

      if (ensure_oldNs(top))
	{
	  GSIVar(topObject, detached) = top->doc;
	}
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
  NSXMLNodeKind	kind = [self kind];
  xmlDocPtr	out;
  xmlChar	*bytes = NULL;
  int		length;
  NSString	*result = nil;

  if (kind != NSXMLDocumentKind && kind != NSXMLElementKind)
    {
      return nil;
    }
  out = GSXMLNewOutputDocument();
  if (kind == NSXMLDocumentKind)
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
  NSXMLNode *c = [[self class] allocWithZone: zone];
  xmlNodePtr original = internal->node.node;
  xmlNodePtr newNode;

  if (original->type == XML_DTD_NODE || isDeclaration(original))
    {
      xmlDtdPtr	d = (xmlDtdPtr)original;
      xmlDocPtr	holder;

      if (original->type == XML_DTD_NODE)
	{
	  holder = GSXMLNewHolder(d->name, d->ExternalID, d->SystemID);
	  GSXMLCopyDeclarations(d, holder->intSubset);
	  newNode = (xmlNodePtr)holder->intSubset;
	}
      else
	{
	  holder = GSXMLNewHolder(NULL, NULL, NULL);
	  newNode = GSXMLAddDeclaration(original, holder->intSubset, NULL);
	}
      c = [c _initWithNode: newNode kind: internal->kind];
      GSIVar(c, detached) = holder;
      GSIVar(c, options) = internal->options;
      return c;
    }
  if (original->type == XML_ELEMENT_NODE
    || original->type == XML_ATTRIBUTE_NODE)
    {
      NSMutableArray	*hidden = [NSMutableArray array];
      NSUInteger	i;

      hide_placeholder_nodes(original, hidden, original->doc, NULL, NO);
      newNode = xmlCopyNode(original, 1);
      for (i = 0; i < [hidden count]; i += 2)
        {
          xmlNodePtr	n = [[hidden objectAtIndex: i] pointerValue];

          n->ns = [[hidden objectAtIndex: i + 1] pointerValue];
        }
    }
  else if (original->type == XML_DOCUMENT_NODE)
    {
      NSMutableArray	*hidden = [NSMutableArray array];
      NSUInteger	i;

      hide_placeholder_nodes(original->children, hidden, (xmlDocPtr)original,
        NULL, YES);
      newNode = xmlCopyNode(original, 1);
      for (i = 0; i < [hidden count]; i += 2)
        {
          xmlNodePtr	n = [[hidden objectAtIndex: i] pointerValue];

          n->ns = [[hidden objectAtIndex: i + 1] pointerValue];
        }
    }
  else
    {
      newNode = xmlCopyNode(original, 1);
    }
  if (newNode->type == XML_DOCUMENT_NODE
    && ((xmlDocPtr)original)->version == NULL
    && ((xmlDocPtr)newNode)->version != NULL)
    {
      xmlFree((xmlChar *)((xmlDocPtr)newNode)->version);
      ((xmlDocPtr)newNode)->version = NULL;
    }
  if (newNode->type == XML_DOCUMENT_NODE
    && ((xmlDocPtr)original)->intSubset != NULL)
    {
      xmlDtdPtr	from = ((xmlDocPtr)original)->intSubset;
      xmlDtdPtr	to;

      if (((xmlDocPtr)newNode)->intSubset != NULL)
	{
	  GSXMLFreeDTD(((xmlDocPtr)newNode)->intSubset);
	}
      to = xmlCreateIntSubset((xmlDocPtr)newNode, from->name,
	from->ExternalID, from->SystemID);
      GSXMLCopyDeclarations(from, to);
    }
  clearPrivatePointers(newNode);

  c = [c _initWithNode: newNode kind: internal->kind];
  if (newNode->type == XML_ELEMENT_NODE || newNode->type == XML_ATTRIBUTE_NODE
    || newNode->type == XML_TEXT_NODE || newNode->type == XML_CDATA_SECTION_NODE
    || newNode->type == XML_COMMENT_NODE || newNode->type == XML_PI_NODE)
    {
      xmlNsPtr		*link;

      /* Out of the tree, the copy has a document of its own, as a detached
       * node has: one inserted elsewhere gives that document up. */
      if (newNode->doc != NULL)
        {
          GSIVar(c, detached) = xmlNewDoc((xmlChar *)"1.0");
          setTreeDoc(newNode, GSIVar(c, detached));
        }
      else if (ensure_oldNs(newNode))
        {
          GSIVar(c, detached) = newNode->doc;
        }

      /* The declarations xmlCopyNode() made for namespaces declared above
       * the original are no declarations of the copy: they are left to be
       * resolved where the copy is inserted, as a detached node's are. */
      link = &newNode->nsDef;
      while (newNode->type == XML_ELEMENT_NODE && *link != NULL)
        {
          xmlNsPtr	cur = *link;
          xmlNsPtr	own;

          for (own = original->nsDef; own != NULL; own = own->next)
            {
              if (xmlStrEqual(own->prefix, cur->prefix)
                && xmlStrEqual(own->href, cur->href))
                {
                  break;
                }
            }
          if (own != NULL)
            {
              link = &cur->next;
              continue;
            }
          *link = cur->next;
          cur->next = NULL;
          ensure_oldNs(newNode);
          for (own = newNode->doc->oldNs; own->next != NULL; own = own->next)
            ;
          own->next = cur;
        }
    }

  GSIVar(c, options) = internal->options;
  if (newNode->type == XML_ELEMENT_NODE
    || newNode->type == XML_ATTRIBUTE_NODE)
    {
      copy_placeholders(original, newNode, original->doc, NO);
    }
  else if (newNode->type == XML_DOCUMENT_NODE)
    {
      copy_placeholders(original->children, newNode->children,
        (xmlDocPtr)original, YES);
    }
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
              if (internal->detached != NULL
                && theNode->doc == internal->detached
                && (theNode->type == XML_DTD_NODE || isDeclaration(theNode)))
                {
                  GSXMLFreeDocument(internal->detached);
                }
              else if (theNode->parent == NULL)
                {
                  if (theNode->type == XML_DOCUMENT_NODE)
                    {
                      GSXMLFreeDocument((xmlDocPtr)theNode);
                    }
                  else if (isDeclaration(theNode))
                    {
                      GSXMLRemoveDeclaration(theNode);
                    }
                  else
                    {
                      xmlDocPtr tmp = theNode->doc;

                      xmlFreeNode(theNode);
                      /* Free the private document we allocated in detach
		       * or ensure_oldNs
		       */
                      if (tmp && tmp == internal->detached)
                        {
                          xmlFreeDoc(tmp);
                        }
                    }
                }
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
      else if (isDeclaration(theNode))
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
          if (theNode->doc)
            {
	      if (theNode->doc == internal->detached
		&& theNode->parent == NULL)
		{
		  return;
		}
              /* Create a private document and move the node over.
               * This is needed so that the strings of the nodes subtree
               * get stored in the dictionary of this new document.
               */
              internal->detached = xmlNewDoc((xmlChar *)"1.0");
              
              /* xmlDOMWrapAdoptNode can crash on some libxml2
	       * versions (e.g., 2.9.14)
               * with namespace nodes. Use manual doc assignment instead.
               * Unlink first to disconnect from parent/siblings
	       */
              xmlUnlinkNode(theNode);
              setTreeDoc(theNode, internal->detached);
              keep_outside_ns(theNode, theNode, NO);
            }
          else
            {
              // separate our node from its parent and siblings
              xmlUnlinkNode(theNode);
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
	holder = GSXMLNewHolder(NULL, NULL, NULL);
	theNode = newDeclaration((theKind == NSXMLElementDeclarationKind)
	  ? XML_ELEMENT_DECL : ((theKind == NSXMLEntityDeclarationKind)
	  ? XML_ENTITY_DECL : XML_NOTATION_NODE), NULL);
	if (theKind == NSXMLEntityDeclarationKind)
	  {
	    ((xmlEntityPtr)theNode)->etype = XML_INTERNAL_GENERAL_ENTITY;
	  }
	linkDeclaration(theNode, holder->intSubset, NULL);
	hashDeclaration(holder->intSubset, theNode);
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
  return isEqualTree(internal->node.node, (xmlNodePtr)[other _node]);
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
  if (isHolderDTD(parent))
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

  if (theNode != NULL && isDeclaration(theNode))
    {
      return declarationValue(theNode);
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
  
  if (isDeclaration(theNode))
    {
      setDeclarationName(theNode, name);
    }
  else if (theNode->type == XML_DTD_NODE)
    {
      freeString(theNode->name, theNode->doc);
      theNode->name = (name == nil) ? NULL : XMLStringCopy(name);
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
          if (ensure_oldNs(theNode))
            {
              internal->detached = theNode->doc;
            }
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
  if (isDeclaration(theNode))
    {
      setDeclarationValue(theNode, string);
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
          if (ensure_oldNs(theNode))
	    {
	      internal->detached = theNode->doc;
	    }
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
