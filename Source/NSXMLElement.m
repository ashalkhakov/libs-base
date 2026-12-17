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

#if defined(HAVE_LIBXML)

#define GSInternal	NSXMLElementInternal

#import "NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLElement)

/* The placeholder for prefix declared at node or an ancestor: a namespace
 * with that prefix and no href, which xmlSearchNs() passes over.
 */
static xmlNsPtr
searchPlaceholderNs(xmlNodePtr node, const xmlChar *prefix)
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

static BOOL
sameURI(NSString *a, NSString *b)
{
  if ([a length] == 0)
    {
      a = nil;
    }
  if ([b length] == 0)
    {
      b = nil;
    }
  return (a == b || [a isEqualToString: b]) ? YES : NO;
}

static NSString *
uriForPrefix(NSXMLElement *element, NSString *prefix)
{
  NSXMLNode	*node;

  if ([prefix isEqualToString: @"xml"])
    {
      return @"http://www.w3.org/XML/1998/namespace";
    }
  for (node = element; [node kind] == NSXMLElementKind; node = [node parent])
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

@implementation NSXMLElement

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL && internal != nil)
    {
      /*
      NSArray *subNodes = [internal->subNodes copy];
      NSEnumerator *enumerator = [subNodes objectEnumerator];
      NSXMLNode *subNode;

      while ((subNode = [enumerator nextObject]) != nil)
        {
          if ([subNode kind] == NSXMLNamespaceKind)
            {
              [self removeNamespaceForPrefix: [subNode name]];
            }
        }
      */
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
      // Without this check this could unset a namespace set via the name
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
  if (tempDoc)
    {
      RELEASE(self);
      self = RETAIN([tempDoc rootElement]);
      [self detach]; // detach from document.
      RELEASE(tempDoc);
    }

  return self;
}

- (id) objectValue
{
  return [self stringValue];
}

- (NSArray*) elementsForName: (NSString*)name
{
  NSMutableArray	*results = [NSMutableArray array];
  NSEnumerator		*e;
  NSXMLNode		*child;
  NSString		*prefix = [[self class] prefixForName: name];

  if ([prefix length] > 0)
    {
      NSString	*uri = uriForPrefix(self, prefix);

      if (uri != nil)
	{
	  return [self elementsForLocalName: [[self class] localNameForName: name]
					URI: uri];
	}
    }
  else
    {
      return [self elementsForLocalName: name URI: uriForPrefix(self, @"")];
    }
  e = [[self children] objectEnumerator];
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
  NSEnumerator		*e = [[self children] objectEnumerator];
  NSXMLNode		*child;

  if ([URI length] == 0)
    {
      URI = nil;
    }
  while ((child = [e nextObject]) != nil)
    {
      if ([child kind] == NSXMLElementKind
	&& [[child localName] isEqualToString: localName]
	&& sameURI([child URI], URI))
	{
	  [results addObject: child];
	}
    }
  return results;
}

- (void) addAttribute: (NSXMLNode*)attribute
{
  xmlNodePtr	theNode = internal->node.node;
  xmlAttrPtr	attr = (xmlAttrPtr)[attribute _node];
  xmlAttrPtr	oldAttr;
  xmlDocPtr	own = NULL;
  NSString	*aName;
  NSXMLNode	*old;
  NSUInteger	place = NSNotFound;

  if (nil == attribute)
    {
      return;
    }
  if ([attribute kind] != NSXMLAttributeKind)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[NSXMLElement-%@] %@ is no attribute",
	NSStringFromSelector(_cmd), attribute];
    }
  if (nil != [attribute parent])
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"Tried to add attribute to multiple parents."];
    }

  aName = [attribute name];

  if ([aName hasPrefix: @"xmlns:"] && [aName length] > 6)
    {
      NSXMLNode *ns;

      ns = [NSXMLNode namespaceWithName: [aName substringFromIndex: 6]
			    stringValue: [attribute stringValue]];
      [self addNamespace: ns];
      return;
    }

  old = [self attributeForName: aName];
  if (old != nil)
    {
      xmlAttrPtr	cur;

      if ([[old stringValue] isEqualToString: [attribute stringValue]])
	{
	  return;
	}
      place = 0;
      for (cur = theNode->properties; cur != NULL && cur != [old _node];
	cur = cur->next)
	{
	  place++;
	}
      [old detach];
    }

  if (attr->ns != NULL)
    {
      xmlNsPtr	ns = attr->ns;
      xmlDocPtr	tmp = attr->doc;
      BOOL 	resolved = NO;
      BOOL	keep = (GSIVar(attribute, hasURI)
	&& (ns->prefix == NULL || *ns->prefix == 0)) ? YES : NO;
    
      if (ns->href == NULL)
        {
          xmlNsPtr newNs = GSXMLScopeNs(theNode, ns->prefix);
          
          if (NULL == newNs)
            {
              newNs = searchPlaceholderNs(theNode, ns->prefix);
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
          xmlNsPtr newNs = xmlSearchNsByHref(theNode->doc, theNode, ns->href);
          
          if (newNs != NULL)
            {
              ns = newNs;
              attr->ns = ns;
              resolved = YES;
            }
        }
      
      if (!resolved && (tmp != NULL))
        {
          xmlNsPtr cur = tmp->oldNs;
          xmlNsPtr last = NULL;
          xmlNsPtr oldNs1;

          // Need to transfer the namespace to the new tree
          // Unlink in old
          while (cur)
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

          // Insert in new
          ensure_oldNs(theNode);
          oldNs1 = theNode->doc->oldNs;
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

#if LIBXML_VERSION >= 20620
      /* Adoption finds a namespace by its href, so it would declare a
       * placeholder that is already in scope again, under a made-up
       * prefix.  Such a one is kept out of the adoption.
       */
      if ((resolved && NULL == ns->href) || keep)
        {
          attr->ns = NULL;
        }
      if (xmlDOMWrapAdoptNode(NULL, attr->doc, (xmlNodePtr)attr,
        theNode->doc, theNode, 0) != 0)
        {
          /* The failed adoption set attr->doc but left the value nodes.  */
          attr->doc = tmp;
          xmlSetTreeDoc((xmlNodePtr)attr, theNode->doc);
        }
      if ((resolved && NULL == ns->href) || keep)
        {
          attr->ns = ns;
        }
#else
      xmlSetTreeDoc((xmlNodePtr)attr, theNode->doc);
#endif
      GSXMLKeepPlaceholders((xmlNodePtr)attr, tmp, theNode->doc, NO);
      if (tmp == GSIVar(attribute, detached))
        {
          GSIVar(attribute, detached) = 0;
        }
      xmlFreeDoc(tmp);

      oldAttr = xmlHasNsProp(theNode, attr->name, ns->href);
    }
  else
    {
      if (attr->doc != NULL && attr->doc == GSIVar(attribute, detached))
        {
          own = attr->doc;
        }
      oldAttr = xmlHasProp(theNode, attr->name);
    }

  if (NULL != oldAttr)
    {
      /*
       * As per Cocoa documentation, we only add the attribute if it's not
       * already set. xmlHasProp() also looks at the DTD for default attributes
       * and we need  to make sure that we only bail out here on #FIXED
       * attributes.
       */

      // Do not replace plain attributes.
      if (XML_ATTRIBUTE_NODE == oldAttr->type)
	{
	  return;
	}
      else if (XML_ATTRIBUTE_DECL == oldAttr->type)
	{
	  // If the attribute is from a DTD, do not replace it if it's #FIXED
	  xmlAttributePtr attrDecl = (xmlAttributePtr)oldAttr;
	  if (XML_ATTRIBUTE_FIXED == attrDecl->def)
	    {
	      return;
	    }
	}
    }
  xmlAddChild(theNode, (xmlNodePtr)attr);
  internal->attributesAdded = YES;
  if (place != NSNotFound && attr->parent == theNode)
    {
      xmlAttrPtr	*link = &theNode->properties;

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
      link = &theNode->properties;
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
  if (own != NULL && own != attr->doc)
    {
      GSIVar(attribute, detached) = 0;
      xmlFreeDoc(own);
    }
  [self _addSubNode: attribute];
}

- (void) removeAttributeForName: (NSString*)name
{
  NSXMLNode *attrNode = [self attributeForName: name];

  [attrNode detach];
}

- (void) setAttributes: (NSArray*)attributes
{
  NSEnumerator	*enumerator = [attributes objectEnumerator];
  NSArray	*currentAttributes = [self attributes]; 
  NSXMLNode	*attribute;
  int 		index;

  // Remove all previous attributes
  for (index = [currentAttributes count]-1; index >= 0; index--)
    {
      NSXMLNode	*attrNode = [currentAttributes objectAtIndex: index];
      NSString	*name = [attrNode name];

      [self removeAttributeForName: name];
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
  NSArray	*currentAttributes = [self attributes]; 
  int 		index;

  // Remove all previous attributes
  for (index = [currentAttributes count]-1; index >= 0; index--)
    {
      NSXMLNode	*attrNode = [currentAttributes objectAtIndex: index];
      NSString	*name = [attrNode name];

      [self removeAttributeForName: name];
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
  NSMutableArray	*attributes;
  xmlNodePtr 		theNode = internal->node.node;
  xmlAttrPtr 		attributeNode = theNode->properties;

  if (attributeNode == NULL && NO == internal->attributesAdded)
    {
      return nil;
    }
  attributes = [NSMutableArray array];

  while (attributeNode)
    {
      NSXMLNode *attribute;

      attribute = [NSXMLNode _objectForNode: (xmlNodePtr)attributeNode];
      [attributes addObject: attribute];
      attributeNode = attributeNode->next;
    }
  return attributes;
}

- (NSXMLNode*) attributeForName: (NSString*)name
{
  NSEnumerator	*e = [[self attributes] objectEnumerator];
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
      NSString	*uri = uriForPrefix(self, prefix);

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
  NSEnumerator	*e = [[self attributes] objectEnumerator];
  NSXMLNode	*attribute;

  if ([URI length] == 0)
    {
      URI = nil;
    }
  while ((attribute = [e nextObject]) != nil)
    {
      if ([[attribute localName] isEqualToString: localName]
	&& sameURI([attribute URI], URI))
	{
	  return attribute;
	}
    }
  return nil;
}

static BOOL
isDefaultPrefix(const xmlChar *prefix)
{
  return (prefix == NULL || *prefix == 0) ? YES : NO;
}

static BOOL
prefixesMatch(const xmlChar *a, const xmlChar *b)
{
  if (isDefaultPrefix(a) || isDefaultPrefix(b))
    {
      return (isDefaultPrefix(a) && isDefaultPrefix(b)) ? YES : NO;
    }
  return xmlStrEqual(a, b) ? YES : NO;
}

static void
rebind_ns(xmlNodePtr node, xmlNsPtr from, xmlNsPtr to);

static NSXMLNode *
namespaceObject(NSXMLElement *element, xmlNsPtr ns)
{
  NSXMLNode	*n = (NSXMLNode*)ns->_private;

  if (n == nil)
    {
      n = [NSXMLNode _objectForNode: (xmlNodePtr)ns];
    }
  if ([n parent] != element)
    {
      [n _setNamespaceParent: element];
      [element _addSubNode: n];
    }
  return n;
}

static void
releaseNamespace(NSXMLElement *element, xmlNsPtr ns)
{
  NSXMLNode	*n = (NSXMLNode*)ns->_private;

  ns->next = NULL;
  if (n != nil)
    {
      [n _setNamespaceParent: nil];
      [element _removeSubNode: n];
    }
  else
    {
      xmlFreeNs(ns);
    }
}

- (void) addNamespace: (NSXMLNode*)aNamespace
{
  xmlNodePtr	theNode = internal->node.node;
  xmlNsPtr	ns;
  xmlNsPtr	*link;

  if (nil == aNamespace)
    {
      return;
    }
  if ([aNamespace kind] != NSXMLNamespaceKind)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[NSXMLElement-%@] %@ is no namespace",
	NSStringFromSelector(_cmd), aNamespace];
    }
  if ([aNamespace parent] != nil)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[NSXMLElement-%@] %@ is declared by an element",
	NSStringFromSelector(_cmd), aNamespace];
    }
  ns = (xmlNsPtr)[aNamespace _node];
  for (link = &theNode->nsDef; *link != NULL; link = &(*link)->next)
    {
      if (prefixesMatch((*link)->prefix, ns->prefix))
	{
	  break;
	}
    }
  if (*link != NULL)
    {
      xmlNsPtr	old = *link;

      if (old->href != NULL && xmlStrEqual(old->href, ns->href))
	{
	  return;
	}
      ns->next = old->next;
      *link = ns;
      rebind_ns(theNode, old, ns);
      releaseNamespace(self, old);
    }
  else
    {
      ns->next = NULL;
      *link = ns;
    }
  [aNamespace _setNamespaceParent: self];
  [self _addSubNode: aNamespace];

  if (theNode->ns == NULL && isDefaultPrefix(ns->prefix)
    && NO == internal->hasURI)
    {
      theNode->ns = ns;
    }
  cleanup_namespaces(theNode, ns);
  GSXMLBindWaiting(theNode, ns);
}

/* The declaration in scope above node, else a placeholder in the document. */
static xmlNsPtr
replacement_ns(xmlNodePtr node, xmlNsPtr ns)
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

/* Point the tree's users of one namespace at another. */
static void
rebind_ns(xmlNodePtr node, xmlNsPtr from, xmlNsPtr to)
{
  if ((node->type == XML_ELEMENT_NODE || node->type == XML_ATTRIBUTE_NODE) && node->ns == from)
    {
      node->ns = to;
    }
  if (node->type == XML_ELEMENT_NODE)
    {
      xmlNodePtr        child;

      for (child = (xmlNodePtr)node->properties; child != NULL; child = child->next)
        {
          rebind_ns(child, from, to);
        }
      for (child = node->children; child != NULL; child = child->next)
        {
          rebind_ns(child, from, to);
        }
    }
}

- (void) removeNamespaceForPrefix: (NSString*)name
{
  xmlNodePtr	theNode = internal->node.node;
  const xmlChar	*prefix = XMLSTRING(name);
  xmlNsPtr	*link;

  for (link = &theNode->nsDef; *link != NULL; link = &(*link)->next)
    {
      xmlNsPtr	cur = *link;

      if (cur->href != NULL && prefixesMatch(cur->prefix, prefix))
	{
	  *link = cur->next;
	  cur->next = NULL;
	  rebind_ns(theNode, cur, replacement_ns(theNode, cur));
	  releaseNamespace(self, cur);
	  return;
	}
    }
}

- (void) setNamespaces: (NSArray*)namespaces
{
  NSEnumerator	*en;
  NSXMLNode	*namespace;
  xmlNodePtr	theNode = internal->node.node;

  while (theNode->nsDef != NULL)
    {
      xmlNsPtr	cur = theNode->nsDef;

      theNode->nsDef = cur->next;
      cur->next = NULL;
      rebind_ns(theNode, cur, replacement_ns(theNode, cur));
      releaseNamespace(self, cur);
    }
  en = [namespaces objectEnumerator];
  while ((namespace = [en nextObject]) != nil)
    {
      [self addNamespace: namespace];
    }
}

- (NSArray*) namespaces
{
  NSMutableArray	*result = nil;
  xmlNsPtr		cur;

  for (cur = internal->node.node->nsDef; cur != NULL; cur = cur->next)
    {
      if (cur->href == NULL)
	{
	  continue;
	}
      if (result == nil)
	{
	  result = [NSMutableArray array];
	}
      [result addObject: namespaceObject(self, cur)];
    }
  return result;
}

- (NSXMLNode*) namespaceForPrefix: (NSString*)name
{
  const xmlChar	*prefix = XMLSTRING(name);
  xmlNsPtr	cur;

  if (name == nil)
    {
      return nil;
    }
  for (cur = internal->node.node->nsDef; cur != NULL; cur = cur->next)
    {
      if (cur->href != NULL && prefixesMatch(cur->prefix, prefix))
	{
	  return namespaceObject(self, cur);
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
  xmlNodePtr	cur;

  if (namespaceURI == nil)
    {
      return nil;
    }
  for (cur = internal->node.node; cur != NULL && cur->type == XML_ELEMENT_NODE;
    cur = cur->parent)
    {
      xmlNsPtr	ns;

      for (ns = cur->nsDef; ns != NULL; ns = ns->next)
	{
	  if (xmlStrEqual(ns->href, XMLSTRING(namespaceURI)))
	    {
	      return StringFromXMLStringPtr(ns->prefix);
	    }
	}
    }
  return nil;
}

- (void) insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  NSXMLNodeKind	theKind;

  if (nil == child)
    {
      return;
    }
  theKind = [child kind];
  switch (theKind)
    {
      case NSXMLElementKind:
      case NSXMLTextKind:
      case NSXMLCommentKind:
      case NSXMLProcessingInstructionKind:
	break;
      default:
	[NSException raise: NSInternalInconsistencyException
		    format: @"[NSXMLElement-%@] an element takes no %@ child",
	  NSStringFromSelector(_cmd), child];
    }
  if (index > [self childCount])
    {
      [NSException raise: NSRangeException
		  format: @"[NSXMLElement-%@] index %lu out of range",
	NSStringFromSelector(_cmd), (unsigned long)index];
    }
  if (nil != [child parent])
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[NSXMLElement-%@] the child has a parent",
	NSStringFromSelector(_cmd)];
    }
  if (theKind == NSXMLElementKind)
    {
      NSXMLNode	*ancestor;

      for (ancestor = self; ancestor != nil; ancestor = [ancestor parent])
	{
	  if (ancestor == child)
	    {
	      [NSException raise: NSInvalidArgumentException
			  format: @"[NSXMLElement-%@] a node may not hold"
		@" its ancestor", NSStringFromSelector(_cmd)];
	    }
	}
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
  NSXMLNode *child;

  if (index >= [self childCount])
    {
      [NSException raise: NSRangeException
                  format: @"index too large"];
    }

  child = [self childAtIndex: index];
  [child detach];
}

- (void) setChildren: (NSArray*)children
{
  NSUInteger count = [self childCount];

  while (count-- > 0)
    {
      [self removeChildAtIndex: count];
    }

  [self insertChildren: children atIndex: 0];
}

- (void) addChild: (NSXMLNode*)child
{
  [self insertChild: child atIndex: [self childCount]];
}

- (void) replaceChildAtIndex: (NSUInteger)index withNode: (NSXMLNode*)theNode
{
  if (index < [self childCount] && [self childAtIndex: index] == theNode)
    {
      return;
    }
  [self insertChild: theNode atIndex: index];
  [self removeChildAtIndex: index + 1];
}

static BOOL
isJoinable(NSXMLNode *node, BOOL preserve)
{
  xmlNodePtr	n = (xmlNodePtr)[node _node];

  if ([node kind] != NSXMLTextKind || n == NULL)
    {
      return NO;
    }
  return (preserve && n->type == XML_CDATA_SECTION_NODE) ? NO : YES;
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

#endif	/* HAVE_LIBXML */
