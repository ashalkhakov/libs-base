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

#ifndef	_INCLUDED_GSXMLTREE_H
#define	_INCLUDED_GSXMLTREE_H

/* A placeholder is a namespace in a document's oldNs list, after the xml
 * namespace: the prefix and URI of a node whose namespace is declared
 * nowhere in its tree.  A detached node lives in a private document of its
 * own, and a DTD or declaration out of a document in a holder document.
 */

/* Supplied by NSXMLNode: whether the object of node had its URI set, marking
 * it so, and recording doc as the private document of the object of top.
 */
BOOL GSXMLNodeHasURI(xmlNodePtr node) GS_ATTRIB_PRIVATE;
void GSXMLSetNodeHasURI(xmlNodePtr node) GS_ATTRIB_PRIVATE;
void GSXMLSetDetachedDocument(xmlNodePtr top, xmlDocPtr doc) GS_ATTRIB_PRIVATE;

/* Namespaces */
BOOL GSXMLSamePrefix(const xmlChar *a, const xmlChar *b) GS_ATTRIB_PRIVATE;
BOOL ensure_oldNs(xmlNodePtr node) GS_ATTRIB_PRIVATE;
xmlNsPtr GSXMLPlaceholderNs(xmlDocPtr doc, const xmlChar *prefix,
  const xmlChar *href) GS_ATTRIB_PRIVATE;
xmlNsPtr GSXMLDeclaredNs(xmlNodePtr node, const xmlChar *prefix)
  GS_ATTRIB_PRIVATE;
xmlNsPtr GSXMLScopeNs(xmlNodePtr node, const xmlChar *prefix)
  GS_ATTRIB_PRIVATE;
xmlNsPtr GSXMLWaitingNs(xmlNodePtr node, const xmlChar *prefix)
  GS_ATTRIB_PRIVATE;
xmlNsPtr GSXMLReplacementNs(xmlNodePtr node, xmlNsPtr ns) GS_ATTRIB_PRIVATE;
void GSXMLRebindNs(xmlNodePtr node, xmlNsPtr from, xmlNsPtr to)
  GS_ATTRIB_PRIVATE;
void cleanup_namespaces(xmlNodePtr node, xmlNsPtr ns) GS_ATTRIB_PRIVATE;
void GSXMLBindWaiting(xmlNodePtr node, xmlNsPtr ns) GS_ATTRIB_PRIVATE;
void GSXMLKeepPlaceholders(xmlNodePtr node, xmlDocPtr from, xmlDocPtr to,
  BOOL siblings) GS_ATTRIB_PRIVATE;

/* Moving, copying and freeing trees.  *detached is the private document of
 * the node moved, set to NULL when the move frees it.
 */
xmlNodePtr GSXMLInsertChild(xmlNodePtr parent, xmlNodePtr child,
  xmlNodePtr before, xmlDocPtr *detached) GS_ATTRIB_PRIVATE;
BOOL GSXMLAddAttribute(xmlNodePtr element, xmlAttrPtr attr, BOOL keep,
  NSUInteger place, xmlDocPtr *detached) GS_ATTRIB_PRIVATE;
xmlDocPtr GSXMLDetachNode(xmlNodePtr node) GS_ATTRIB_PRIVATE;
xmlNodePtr GSXMLCopyTree(xmlNodePtr original, xmlDocPtr *detached)
  GS_ATTRIB_PRIVATE;
void GSXMLCopyPlaceholders(xmlNodePtr original, xmlNodePtr copy)
  GS_ATTRIB_PRIVATE;
void GSXMLFreeNode(xmlNodePtr node, xmlDocPtr detached) GS_ATTRIB_PRIVATE;
BOOL GSXMLIsEqualTree(xmlNodePtr a, xmlNodePtr b) GS_ATTRIB_PRIVATE;
void GSXMLJoinParsedText(xmlNodePtr node) GS_ATTRIB_PRIVATE;

/* DTDs and their declarations */
BOOL GSXMLIsDeclaration(xmlNodePtr n) GS_ATTRIB_PRIVATE;
BOOL GSXMLIsHolderDTD(xmlNodePtr n) GS_ATTRIB_PRIVATE;
xmlDocPtr GSXMLNewHolder(const xmlChar *name, const xmlChar *publicID,
  const xmlChar *systemID) GS_ATTRIB_PRIVATE;
xmlDtdPtr GSXMLParseDTD(NSData *data) GS_ATTRIB_PRIVATE;
xmlNodePtr GSXMLNewDeclaration(xmlElementType type, xmlDocPtr *holder)
  GS_ATTRIB_PRIVATE;
void GSXMLSetDTDName(xmlDtdPtr dtd, NSString *name) GS_ATTRIB_PRIVATE;
xmlNodePtr GSXMLAddDeclaration(xmlNodePtr src, xmlDtdPtr dtd,
  xmlNodePtr before) GS_ATTRIB_PRIVATE;
void GSXMLAddNotationNodes(xmlDtdPtr dtd, xmlDtdPtr from) GS_ATTRIB_PRIVATE;
void GSXMLCopyDeclarations(xmlDtdPtr from, xmlDtdPtr to) GS_ATTRIB_PRIVATE;
void GSXMLRemoveDeclaration(xmlNodePtr n) GS_ATTRIB_PRIVATE;
void GSXMLSetDeclarationType(xmlNodePtr n, int type) GS_ATTRIB_PRIVATE;
void GSXMLSetDeclarationField(xmlNodePtr n, const xmlChar **field,
  NSString *value) GS_ATTRIB_PRIVATE;
NSString *GSXMLDeclarationValue(xmlNodePtr n) GS_ATTRIB_PRIVATE;
void GSXMLSetDeclarationValue(xmlNodePtr n, NSString *value) GS_ATTRIB_PRIVATE;
void GSXMLSetDeclarationName(xmlNodePtr n, NSString *name) GS_ATTRIB_PRIVATE;
NSString *GSXMLDeclarationString(xmlNodePtr declaration) GS_ATTRIB_PRIVATE;
void GSXMLFreeDTD(xmlDtdPtr dtd) GS_ATTRIB_PRIVATE;
void GSXMLFreeDocument(xmlDocPtr doc) GS_ATTRIB_PRIVATE;

#endif
