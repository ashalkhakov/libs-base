/* Helpers working on libxml2 trees for the NSXML classes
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

#if defined(HAVE_LIBXML)

#import "Foundation/NSCharacterSet.h"
#import "Foundation/NSValue.h"
#import "NSXMLPrivate.h"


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

	  if (equalPrefix && NO == GSXMLNodeHasURI(node)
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

BOOL
GSXMLSamePrefix(const xmlChar *a, const xmlChar *b)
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
	  if (cur->href != NULL && GSXMLSamePrefix(cur->prefix, prefix))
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
	  if (GSXMLSamePrefix(cur->prefix, ns->prefix))
	    {
	      redeclared = YES;
	    }
	}
      if (redeclared)
	{
	  continue;
	}
      if (NO == GSXMLNodeHasURI(child)
	&& ((child->ns == NULL && ns->prefix == NULL)
	  || (child->ns != NULL && child->ns->href == NULL
	    && GSXMLSamePrefix(child->ns->prefix, ns->prefix))))
	{
	  child->ns = ns;
	}
      for (attr = child->properties; attr != NULL; attr = attr->next)
	{
	  if (attr->ns != NULL && attr->ns->href == NULL
	    && GSXMLSamePrefix(attr->ns->prefix, ns->prefix)
	    && NO == GSXMLNodeHasURI((xmlNodePtr)attr))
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
      GSXMLSetDetachedDocument(top, tmp);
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
              ensure_oldNs(to);
              to->ns = GSXMLPlaceholderNs(to->doc, from->ns->prefix,
                from->ns->href);
              if (GSXMLNodeHasURI(from))
                {
                  GSXMLSetNodeHasURI(to);
                }
            }
          else if (from->ns == NULL && to->ns == NULL)
            {
              if (GSXMLNodeHasURI(from))
                {
                  GSXMLSetNodeHasURI(to);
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

static void
rebindSiblings(xmlNodePtr node, xmlNsPtr from, xmlNsPtr to)
{
  for (; node != NULL; node = node->next)
    {
      GSXMLRebindNs(node, from, to);
    }
}

void
GSXMLRebindNs(xmlNodePtr node, xmlNsPtr from, xmlNsPtr to)
{
  if (node->type == XML_ELEMENT_NODE || node->type == XML_ATTRIBUTE_NODE)
    {
      if (node->ns == from)
        {
          node->ns = to;
        }
      if (node->type == XML_ELEMENT_NODE)
        {
          rebindSiblings((xmlNodePtr)node->properties, from, to);
        }
      rebindSiblings(node->children, from, to);
    }
}

xmlNsPtr
GSXMLWaitingNs(xmlNodePtr node, const xmlChar *prefix)
{
  for (; node != NULL && node->type == XML_ELEMENT_NODE; node = node->parent)
    {
      xmlNsPtr	cur;

      for (cur = node->nsDef; cur != NULL; cur = cur->next)
	{
	  if (NULL == cur->href && xmlStrEqual(cur->prefix, prefix))
	    {
	      return cur;
	    }
	}
    }
  return NULL;
}

xmlNsPtr
GSXMLReplacementNs(xmlNodePtr node, xmlNsPtr ns)
{
  xmlNsPtr      found;

  found = GSXMLScopeNs(node->parent, ns->prefix);
  if (found != NULL && xmlStrEqual(found->href, ns->href))
    {
      return found;
    }
  if (node->doc == NULL || xmlSearchNs(node->doc, node, (const xmlChar *)"xml") == NULL)
    {
      return NULL;
    }
  for (found = node->doc->oldNs; found != NULL; found = found->next)
    {
      if (xmlStrEqual(found->prefix, ns->prefix) && xmlStrEqual(found->href, ns->href))
        {
          return found;
        }
    }
  found = xmlNewNs(NULL, ns->href, ns->prefix);
  found->next = node->doc->oldNs->next;
  node->doc->oldNs->next = found;
  return found;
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
      GSXMLRebindNs(child, copy, ns);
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

BOOL
GSXMLIsEqualTree(xmlNodePtr nodeA, xmlNodePtr nodeB)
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
  while (GSXMLIsEqualTree(childA, childB))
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

BOOL
GSXMLIsDeclaration(xmlNodePtr n)
{
  return (n->type == XML_ELEMENT_DECL || n->type == XML_ATTRIBUTE_DECL
    || n->type == XML_ENTITY_DECL || n->type == XML_NOTATION_NODE)
    ? YES : NO;
}

BOOL
GSXMLIsHolderDTD(xmlNodePtr p)
{
  return (p != NULL && p->type == XML_DTD_NODE && p->_private == NULL
    && p->parent == NULL) ? YES : NO;
}

xmlNodePtr
GSXMLNewDeclaration(xmlElementType type, xmlDocPtr *holder)
{
  xmlNodePtr	n = newDeclaration(type, NULL);

  *holder = GSXMLNewHolder(NULL, NULL, NULL);
  if (type == XML_ENTITY_DECL)
    {
      ((xmlEntityPtr)n)->etype = XML_INTERNAL_GENERAL_ENTITY;
    }
  linkDeclaration(n, (*holder)->intSubset, NULL);
  hashDeclaration((*holder)->intSubset, n);
  return n;
}

void
GSXMLSetDTDName(xmlDtdPtr dtd, NSString *name)
{
  freeString(dtd->name, dtd->doc);
  dtd->name = (name == nil) ? NULL : XMLStringCopy(name);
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

NSString *
GSXMLDeclarationValue(xmlNodePtr n)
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

void
GSXMLSetDeclarationValue(xmlNodePtr n, NSString *value)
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

void
GSXMLSetDeclarationName(xmlNodePtr n, NSString *name)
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

static void
takePlaceholders(xmlNodePtr parent, xmlNodePtr child, xmlDocPtr tmp)
{
  xmlNsPtr	ns = tmp->oldNs;
  xmlNsPtr	last = NULL;

  while (ns != NULL)
    {
      BOOL	resolved = NO;
      xmlNsPtr	ns1 = GSXMLScopeNs(parent, ns->prefix);

      if (ns1 != NULL
	&& (ns->href == NULL || xmlStrEqual(ns1->href, ns->href)))
	{
	  cleanup_namespaces(child, ns1);
	  resolved = YES;
	}
      if (!resolved)
	{
	  xmlNsPtr	cur = ns;
	  xmlNsPtr	oldNs1;
	  xmlNsPtr	same = NULL;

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
	      for (oldNs1 = parent->doc->oldNs; oldNs1 != NULL;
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
	      cleanup_namespaces(child, same);
	      xmlFreeNs(cur);
	    }
	  else
	    {
	      for (oldNs1 = parent->doc->oldNs; oldNs1->next != NULL;
		oldNs1 = oldNs1->next)
		;
	      oldNs1->next = cur;
	    }
	}
      else
	{
	  last = ns;
	  ns = ns->next;
	}
    }
}

static void
adoptTree(xmlNodePtr parent, xmlNodePtr child, xmlDocPtr tmp)
{
#if LIBXML_VERSION >= 21200
  if (child->type != XML_TEXT_NODE && parent->type != XML_TEXT_NODE)
    {
      updateTreeDocManually(child, parent->doc);
    }
#elif LIBXML_VERSION >= 20620
  NSUInteger		count = declare_placeholders(parent);
  NSMutableArray	*hidden = [NSMutableArray array];
  NSUInteger		i;

  hide_placeholder_nodes(child, hidden, tmp, parent->doc, NO);
  xmlDOMWrapAdoptNode(NULL, child->doc, child, parent->doc, parent, 0);
  unbind_placeholders(parent, count, child);
  for (i = 0; i < [hidden count]; i += 2)
    {
      xmlNodePtr	n = [[hidden objectAtIndex: i] pointerValue];

      n->ns = [[hidden objectAtIndex: i + 1] pointerValue];
      keep_placeholder(tmp, n->ns, parent->doc);
    }
#else
  xmlSetTreeDoc(child, parent->doc);
#endif
}

static void
linkText(xmlNodePtr parent, xmlNodePtr child, xmlNodePtr before)
{
#if LIBXML_VERSION >= 21200
  if (child->doc != parent->doc)
    {
      updateTreeDocManually(child, parent->doc);
    }
  if (child->type == XML_TEXT_NODE && child->name != NULL)
    {
      child->name = xmlStrdup((const xmlChar*)"text");
    }
  child->parent = parent;
#else
  child->parent = parent;
  xmlSetTreeDoc(child, parent->doc);
#endif
  if (before != NULL)
    {
      xmlNodePtr	prev = before->prev;

      before->prev = child;
      child->next = before;
      if (prev != NULL)
	{
	  child->prev = prev;
	  prev->next = child;
	}
      else
	{
	  parent->children = child;
	}
    }
  else if (parent->last != NULL)
    {
      parent->last->next = child;
      child->prev = parent->last;
      parent->last = child;
    }
  else
    {
      parent->children = child;
      parent->last = child;
    }
}

static void
inheritNs(xmlNodePtr parent, xmlNodePtr child)
{
  const xmlChar	*prefix = (child->ns == NULL) ? NULL : child->ns->prefix;
  const xmlChar	*uri = NULL;
  xmlNsPtr	cur;

  for (cur = child->nsDef; cur != NULL; cur = cur->next)
    {
      if (cur->href != NULL && GSXMLSamePrefix(cur->prefix, prefix))
	{
	  return;
	}
    }
  if (parent->ns != NULL && parent->ns->href != NULL
    && GSXMLSamePrefix(parent->ns->prefix, prefix))
    {
      uri = parent->ns->href;
    }
  if (uri == NULL)
    {
      cur = GSXMLDeclaredNs(parent, prefix);
      if (cur != NULL && *cur->href != 0)
	{
	  uri = cur->href;
	}
    }
  if (uri != NULL)
    {
      ensure_oldNs(parent);
      child->ns = GSXMLPlaceholderNs(parent->doc, prefix, uri);
      GSXMLSetNodeHasURI(child);
    }
}

xmlNodePtr
GSXMLInsertChild(xmlNodePtr parent, xmlNodePtr child, xmlNodePtr before,
  xmlDocPtr *detached)
{
  xmlDocPtr	tmp = child->doc;

  if (child->type == XML_NAMESPACE_DECL)
    {
      return NULL;
    }
  if (tmp != NULL)
    {
      ensure_oldNs(parent);
      takePlaceholders(parent, child, tmp);
      adoptTree(parent, child, tmp);
      GSXMLKeepPlaceholders(child, tmp, parent->doc, NO);
      if (tmp == *detached)
	{
	  *detached = NULL;
	}
      xmlFreeDoc(tmp);
    }
  if (child->type != XML_TEXT_NODE && parent->type != XML_TEXT_NODE)
    {
      xmlNodePtr	added;

      if (before == NULL)
	{
	  added = xmlAddChild(parent, child);
	}
      else
	{
	  added = xmlAddPrevSibling(before, child);
	}
      if (added != child)
	{
	  return added;
	}
    }
  else
    {
      linkText(parent, child, before);
    }
  if (child->type == XML_ELEMENT_NODE && parent->type == XML_ELEMENT_NODE
    && NO == GSXMLNodeHasURI(child)
    && (child->ns == NULL || child->ns->href == NULL))
    {
      inheritNs(parent, child);
    }
  return child;
}

xmlDocPtr
GSXMLDetachNode(xmlNodePtr node)
{
  xmlDocPtr	doc = NULL;

  xmlUnlinkNode(node);
  if (node->doc != NULL)
    {
      doc = xmlNewDoc((xmlChar *)"1.0");
      setTreeDoc(node, doc);
      keep_outside_ns(node, node, NO);
    }
  return doc;
}

void
GSXMLFreeNode(xmlNodePtr node, xmlDocPtr detached)
{
  if (detached != NULL && node->doc == detached
    && (node->type == XML_DTD_NODE || GSXMLIsDeclaration(node)))
    {
      GSXMLFreeDocument(detached);
    }
  else if (node->parent == NULL)
    {
      if (node->type == XML_DOCUMENT_NODE)
	{
	  GSXMLFreeDocument((xmlDocPtr)node);
	}
      else if (GSXMLIsDeclaration(node))
	{
	  GSXMLRemoveDeclaration(node);
	}
      else
	{
	  xmlDocPtr	doc = node->doc;

	  xmlFreeNode(node);
	  if (doc != NULL && doc == detached)
	    {
	      xmlFreeDoc(doc);
	    }
	}
    }
}

static xmlNodePtr
copyHiding(xmlNodePtr original, xmlNodePtr from, xmlDocPtr doc, BOOL siblings)
{
  NSMutableArray	*hidden = [NSMutableArray array];
  xmlNodePtr		copy;
  NSUInteger		i;

  hide_placeholder_nodes(from, hidden, doc, NULL, siblings);
  copy = xmlCopyNode(original, 1);
  for (i = 0; i < [hidden count]; i += 2)
    {
      xmlNodePtr	n = [[hidden objectAtIndex: i] pointerValue];

      n->ns = [[hidden objectAtIndex: i + 1] pointerValue];
    }
  return copy;
}

static void
keepOutsideDeclarations(xmlNodePtr original, xmlNodePtr copy)
{
  xmlNsPtr	*link = &copy->nsDef;

  while (copy->type == XML_ELEMENT_NODE && *link != NULL)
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
      ensure_oldNs(copy);
      for (own = copy->doc->oldNs; own->next != NULL; own = own->next)
	;
      own->next = cur;
    }
}

xmlNodePtr
GSXMLCopyTree(xmlNodePtr original, xmlDocPtr *detached)
{
  xmlNodePtr	copy;

  *detached = NULL;
  if (original->type == XML_DTD_NODE)
    {
      xmlDtdPtr	d = (xmlDtdPtr)original;

      *detached = GSXMLNewHolder(d->name, d->ExternalID, d->SystemID);
      GSXMLCopyDeclarations(d, (*detached)->intSubset);
      return (xmlNodePtr)(*detached)->intSubset;
    }
  if (GSXMLIsDeclaration(original))
    {
      *detached = GSXMLNewHolder(NULL, NULL, NULL);
      return GSXMLAddDeclaration(original, (*detached)->intSubset, NULL);
    }
  if (original->type == XML_ELEMENT_NODE
    || original->type == XML_ATTRIBUTE_NODE)
    {
      copy = copyHiding(original, original, original->doc, NO);
    }
  else if (original->type == XML_DOCUMENT_NODE)
    {
      copy = copyHiding(original, original->children, (xmlDocPtr)original,
	YES);
    }
  else
    {
      copy = xmlCopyNode(original, 1);
    }
  if (copy->type == XML_DOCUMENT_NODE)
    {
      xmlDocPtr	from = (xmlDocPtr)original;
      xmlDocPtr	to = (xmlDocPtr)copy;

      if (from->version == NULL && to->version != NULL)
	{
	  xmlFree((xmlChar *)to->version);
	  to->version = NULL;
	}
      if (from->intSubset != NULL)
	{
	  xmlDtdPtr	dtd;

	  if (to->intSubset != NULL)
	    {
	      GSXMLFreeDTD(to->intSubset);
	    }
	  dtd = xmlCreateIntSubset(to, from->intSubset->name,
	    from->intSubset->ExternalID, from->intSubset->SystemID);
	  GSXMLCopyDeclarations(from->intSubset, dtd);
	}
    }
  clearPrivatePointers(copy);
  if (copy->type == XML_ELEMENT_NODE || copy->type == XML_ATTRIBUTE_NODE
    || copy->type == XML_TEXT_NODE || copy->type == XML_CDATA_SECTION_NODE
    || copy->type == XML_COMMENT_NODE || copy->type == XML_PI_NODE)
    {
      if (copy->doc != NULL)
	{
	  *detached = xmlNewDoc((xmlChar *)"1.0");
	  setTreeDoc(copy, *detached);
	}
      else if (ensure_oldNs(copy))
	{
	  *detached = copy->doc;
	}
      keepOutsideDeclarations(original, copy);
    }
  return copy;
}

void
GSXMLCopyPlaceholders(xmlNodePtr original, xmlNodePtr copy)
{
  if (copy->type == XML_ELEMENT_NODE || copy->type == XML_ATTRIBUTE_NODE)
    {
      copy_placeholders(original, copy, original->doc, NO);
    }
  else if (copy->type == XML_DOCUMENT_NODE)
    {
      copy_placeholders(original->children, copy->children,
	(xmlDocPtr)original, YES);
    }
}

static void
moveWaitingNs(xmlNsPtr ns, xmlDocPtr tmp, xmlNodePtr element)
{
  xmlNsPtr	cur = tmp->oldNs;
  xmlNsPtr	last = NULL;
  xmlNsPtr	end;

  while (cur != NULL)
    {
      if (cur == ns)
	{
	  if (last == NULL)
	    {
	      tmp->oldNs = NULL;
	    }
	  else
	    {
	      last->next = cur->next;
	    }
	  cur->next = NULL;
	  break;
	}
      last = cur;
      cur = cur->next;
    }
  ensure_oldNs(element);
  for (end = element->doc->oldNs; end->next != NULL; end = end->next)
    ;
  end->next = cur;
}

static void
placeAttribute(xmlNodePtr element, xmlAttrPtr attr, NSUInteger place)
{
  xmlAttrPtr	*link = &element->properties;

  while (*link != attr)
    {
      link = &(*link)->next;
    }
  *link = attr->next;
  if (attr->next != NULL)
    {
      attr->next->prev = attr->prev;
    }
  attr->next = NULL;
  attr->prev = NULL;
  link = &element->properties;
  while (place-- > 0 && *link != NULL)
    {
      attr->prev = *link;
      link = &(*link)->next;
    }
  attr->next = *link;
  if (*link != NULL)
    {
      (*link)->prev = attr;
    }
  *link = attr;
}

BOOL
GSXMLAddAttribute(xmlNodePtr element, xmlAttrPtr attr, BOOL keep,
  NSUInteger place, xmlDocPtr *detached)
{
  xmlAttrPtr	oldAttr;
  xmlDocPtr	own = NULL;

  if (attr->ns != NULL)
    {
      xmlNsPtr	ns = attr->ns;
      xmlDocPtr	tmp = attr->doc;
      BOOL	resolved = NO;

      if (ns->href == NULL)
	{
	  xmlNsPtr	newNs = GSXMLScopeNs(element, ns->prefix);

	  if (NULL == newNs)
	    {
	      newNs = GSXMLWaitingNs(element, ns->prefix);
	    }
	  if (newNs != NULL)
	    {
	      ns = newNs;
	      attr->ns = ns;
	      resolved = YES;
	    }
	}
      else if (NO == keep)
	{
	  xmlNsPtr	newNs;

	  newNs = xmlSearchNsByHref(element->doc, element, ns->href);
	  if (newNs != NULL)
	    {
	      ns = newNs;
	      attr->ns = ns;
	      resolved = YES;
	    }
	}
      if (!resolved && tmp != NULL)
	{
	  moveWaitingNs(ns, tmp, element);
	}
#if LIBXML_VERSION >= 20620
      if ((resolved && NULL == ns->href) || keep)
	{
	  attr->ns = NULL;
	}
      if (xmlDOMWrapAdoptNode(NULL, attr->doc, (xmlNodePtr)attr,
	element->doc, element, 0) != 0)
	{
	  attr->doc = tmp;
	  xmlSetTreeDoc((xmlNodePtr)attr, element->doc);
	}
      if ((resolved && NULL == ns->href) || keep)
	{
	  attr->ns = ns;
	}
#else
      xmlSetTreeDoc((xmlNodePtr)attr, element->doc);
#endif
      GSXMLKeepPlaceholders((xmlNodePtr)attr, tmp, element->doc, NO);
      if (tmp == *detached)
	{
	  *detached = NULL;
	}
      xmlFreeDoc(tmp);
      oldAttr = xmlHasNsProp(element, attr->name, ns->href);
    }
  else
    {
      if (attr->doc != NULL && attr->doc == *detached)
	{
	  own = attr->doc;
	}
      oldAttr = xmlHasProp(element, attr->name);
    }

  if (oldAttr != NULL)
    {
      if (XML_ATTRIBUTE_NODE == oldAttr->type)
	{
	  return NO;
	}
      else if (XML_ATTRIBUTE_DECL == oldAttr->type
	&& XML_ATTRIBUTE_FIXED == ((xmlAttributePtr)oldAttr)->def)
	{
	  return NO;
	}
    }
  xmlAddChild(element, (xmlNodePtr)attr);
  if (place != NSNotFound && attr->parent == element)
    {
      placeAttribute(element, attr, place);
    }
  if (own != NULL && own != attr->doc)
    {
      *detached = NULL;
      xmlFreeDoc(own);
    }
  return YES;
}

void
GSXMLJoinParsedText(xmlNodePtr node)
{
  xmlNodePtr	cur = node->children;

  while (cur != NULL)
    {
      xmlNodePtr	next = cur->next;

      if (cur->type == XML_ENTITY_REF_NODE)
	{
	  xmlChar	*content = xmlNodeGetContent(cur);
	  xmlNodePtr	text = xmlNewDocText(cur->doc,
	    (content == NULL) ? (const xmlChar *)"" : content);

	  if (content != NULL)
	    {
	      xmlFree(content);
	    }
	  xmlReplaceNode(cur, text);
	  xmlFreeNode(cur);
	  cur = text;
	}
      if ((cur->type == XML_TEXT_NODE || cur->type == XML_CDATA_SECTION_NODE)
	&& (cur->content == NULL || *cur->content == 0))
	{
	  xmlUnlinkNode(cur);
	  xmlFreeNode(cur);
	}
      else if (cur->type == XML_TEXT_NODE && cur->prev != NULL
	&& cur->prev->type == XML_TEXT_NODE)
	{
	  xmlNodeAddContent(cur->prev, cur->content);
	  xmlUnlinkNode(cur);
	  xmlFreeNode(cur);
	}
      else if (cur->type == XML_ELEMENT_NODE)
	{
	  GSXMLJoinParsedText(cur);
	}
      cur = next;
    }
}

#endif /* HAVE_LIBXML */
