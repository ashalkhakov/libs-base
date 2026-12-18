/* Implementation for NSXMLDTDNode for GNUStep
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

#define GSInternal	NSXMLDTDNodeInternal

#import	"NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLDTDNode)

@implementation NSXMLDTDNode

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
    }
  DEALLOC
}

- (NSXMLDTDNodeKind) DTDKind
{
  xmlNodePtr	n = internal->node.node;

  switch (n->type)
    {
      case XML_ENTITY_DECL:
	switch (((xmlEntityPtr)n)->etype)
	  {
	    case XML_EXTERNAL_GENERAL_PARSED_ENTITY:
	      return NSXMLEntityParsedKind;
	    case XML_EXTERNAL_GENERAL_UNPARSED_ENTITY:
	      return NSXMLEntityUnparsedKind;
	    case XML_INTERNAL_PARAMETER_ENTITY:
	    case XML_EXTERNAL_PARAMETER_ENTITY:
	      return NSXMLEntityParameterKind;
	    case XML_INTERNAL_PREDEFINED_ENTITY:
	      return NSXMLEntityPredefined;
	    default:
	      return NSXMLEntityGeneralKind;
	  }
      case XML_ATTRIBUTE_DECL:
	return NSXMLAttributeCDATAKind
	  + (((xmlAttributePtr)n)->atype - XML_ATTRIBUTE_CDATA);
      case XML_ELEMENT_DECL:
	return NSXMLElementDeclarationUndefinedKind
	  + (((xmlElementPtr)n)->etype - XML_ELEMENT_TYPE_UNDEFINED);
      default:
	return internal->DTDKind;
    }
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLDTDNode);
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  if (NSXMLEntityDeclarationKind == theKind
    || NSXMLElementDeclarationKind == theKind
    || NSXMLNotationDeclarationKind == theKind)
    {
      self = [super initWithKind: theKind options: theOptions];
    }
  else
    {
      RELEASE(self);
      /* This cast is here to keep clang quite that expects an init* method to 
       * return an object of the same class, which is not true here.
       */
      self = (NSXMLDTDNode*)[[NSXMLNode alloc] initWithKind: theKind
                                                    options: theOptions];
    }
  return self;
}

- (id) initWithXMLString: (NSString*)string
{
  xmlDtdPtr	parsed;
  NSXMLDTD	*dtd;
  NSXMLDTDNode	*declaration = nil;

  RELEASE(self);
  parsed = GSXMLParseDTD([string dataUsingEncoding: NSUTF8StringEncoding]);
  if (parsed == NULL)
    {
      return nil;
    }
  dtd = [[NSXMLDTD alloc] init];
  GSXMLCopyDeclarations(parsed, [dtd _node]);
  GSXMLAddNotationNodes([dtd _node], parsed);
  GSXMLFreeDTD(parsed);
  if ([dtd childCount] > 0)
    {
      declaration = (NSXMLDTDNode*)RETAIN([dtd childAtIndex: 0]);
      [declaration detach];
    }
  RELEASE(dtd);
  return declaration;
}

- (BOOL) isExternal
{
  if ([self systemID])
    {
      return YES;
    }
  return NO;
}

- (NSString*) notationName
{
  xmlNodePtr	n = internal->node.node;

  if (n->type == XML_ENTITY_DECL
    && ((xmlEntityPtr)n)->etype == XML_EXTERNAL_GENERAL_UNPARSED_ENTITY)
    {
      return StringFromXMLStringPtr(((xmlEntityPtr)n)->content);
    }
  return nil;
}

- (NSString*) publicID
{
  xmlNodePtr	n = internal->node.node;

  if (n->type == XML_ENTITY_DECL || n->type == XML_NOTATION_NODE)
    {
      return StringFromXMLStringPtr(((xmlEntityPtr)n)->ExternalID);
    }
  return nil;
}

- (void) setDTDKind: (NSXMLDTDNodeKind)nodeKind
{
  xmlNodePtr	n = internal->node.node;
  int		type = -1;

  internal->DTDKind = nodeKind;
  switch (n->type)
    {
      case XML_ENTITY_DECL:
	switch (nodeKind)
	  {
	    case NSXMLEntityGeneralKind:
	      type = XML_INTERNAL_GENERAL_ENTITY;
	      break;
	    case NSXMLEntityParsedKind:
	      type = XML_EXTERNAL_GENERAL_PARSED_ENTITY;
	      break;
	    case NSXMLEntityUnparsedKind:
	      type = XML_EXTERNAL_GENERAL_UNPARSED_ENTITY;
	      break;
	    case NSXMLEntityParameterKind:
	      type = (((xmlEntityPtr)n)->SystemID == NULL)
		? XML_INTERNAL_PARAMETER_ENTITY
		: XML_EXTERNAL_PARAMETER_ENTITY;
	      break;
	    case NSXMLEntityPredefined:
	      type = XML_INTERNAL_PREDEFINED_ENTITY;
	      break;
	    default:
	      break;
	  }
	break;
      case XML_ATTRIBUTE_DECL:
	if (nodeKind >= NSXMLAttributeCDATAKind
	  && nodeKind <= NSXMLAttributeNotationKind)
	  {
	    type = XML_ATTRIBUTE_CDATA + (nodeKind - NSXMLAttributeCDATAKind);
	  }
	break;
      case XML_ELEMENT_DECL:
	if (nodeKind >= NSXMLElementDeclarationUndefinedKind
	  && nodeKind <= NSXMLElementDeclarationElementKind)
	  {
	    type = XML_ELEMENT_TYPE_UNDEFINED
	      + (nodeKind - NSXMLElementDeclarationUndefinedKind);
	  }
	break;
      default:
	break;
    }
  if (type >= 0)
    {
      GSXMLSetDeclarationType(n, type);
    }
}

- (void) setNotationName: (NSString*)notationName
{
  xmlNodePtr	n = internal->node.node;

  if (n->type == XML_ENTITY_DECL)
    {
      xmlEntityPtr	e = (xmlEntityPtr)n;

      GSXMLSetDeclarationField(n, (const xmlChar **)&e->content, notationName);
      e->length = (e->content == NULL) ? 0 : xmlStrlen(e->content);
      if (notationName != nil)
	{
	  GSXMLSetDeclarationType(n, XML_EXTERNAL_GENERAL_UNPARSED_ENTITY);
	}
    }
}

- (void) setPublicID: (NSString*)publicID
{
  xmlNodePtr	n = internal->node.node;

  if (n->type == XML_ENTITY_DECL || n->type == XML_NOTATION_NODE)
    {
      GSXMLSetDeclarationField(n, &((xmlEntityPtr)n)->ExternalID, publicID);
    }
}

- (void) setSystemID: (NSString*)systemID
{
  xmlNodePtr	n = internal->node.node;

  if (n->type == XML_ENTITY_DECL || n->type == XML_NOTATION_NODE)
    {
      GSXMLSetDeclarationField(n, &((xmlEntityPtr)n)->SystemID, systemID);
    }
}

- (NSString*) systemID
{
  xmlNodePtr	n = internal->node.node;

  if (n->type == XML_ENTITY_DECL || n->type == XML_NOTATION_NODE)
    {
      return StringFromXMLStringPtr(((xmlEntityPtr)n)->SystemID);
    }
  return nil;
}

@end

#endif	/* HAVE_LIBXML */
