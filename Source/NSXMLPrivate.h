/* Private header for the NSXML classes
   Copyright (C) 2009 Free Software Foundation, Inc.

   Written by:  Richard Frith-Macdonald <rfm@gnu.org>
   Created: Februrary 2009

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

#ifndef	_INCLUDED_NSXMLPRIVATE_H
#define	_INCLUDED_NSXMLPRIVATE_H

#import "common.h"
#import "GSPrivate.h"

#define	EXPOSE_NSXMLDTD_IVARS	1
#define	EXPOSE_NSXMLDTDNode_IVARS	1
#define	EXPOSE_NSXMLDocument_IVARS	1
#define	EXPOSE_NSXMLElement_IVARS	1
#define	EXPOSE_NSXMLNode_IVARS	1

/* Instance variables for NSXMLNode.  This macro needs to be defined before
 * the NSXMLNode.h header is imported and before GSInternal.h is imported.
 *
 * A node owns its tree: 'children' retains the child nodes of a document,
 * element or DTD, and each child points back at its 'parent' without
 * retaining it.  An element's attributes and namespaces are held the same
 * way (see GS_NSXMLElement_IVARS).
 *
 * 'name' is the qualified name of an element, attribute or declaration,
 * the target of a processing instruction, or the prefix of a namespace.
 * 'URI' is the namespace URI given to an element or attribute (nil when
 * it comes from the namespaces in scope), or a document's URI.
 * 'objectValue' is the value of a leaf node: its string value is made
 * from it.
 */
#define GS_NSXMLNode_IVARS \
  NSUInteger	  	kind; \
  NSUInteger      	options; \
  NSXMLNode		*parent; \
  NSString		*nodeName; \
  NSString		*nodeURI; \
  BOOL			hasURI; \
  id              	objectValue; \
  NSMutableArray 	*childNodes; \


/* When using the non-fragile ABI, the instance variables are exposed to the
 * compiler within the class declaration, so we don't need to incorporate
 * superclass variables into the subclass declaration.
 * But with the fragile ABI we need to allocate a single internal structure
 * containing the private variables for both the subclass and the superclass.
 */
#if	GS_NONFRAGILE
#define	SUPERIVARS(X)
#else
#define	SUPERIVARS(X)	X
#endif

#define GS_NSXMLDocument_IVARS SUPERIVARS(GS_NSXMLNode_IVARS) \
  NSString     		*MIMEType; \
  NSInteger		contentKind; \
  NSString		*charset; \
  NSString		*versionString; \
  NSInteger		standaloneValue; \
  NSXMLDTD		*DTD; \

#define GS_NSXMLDTD_IVARS SUPERIVARS(GS_NSXMLNode_IVARS) \
  NSString		*publicIdentifier; \
  NSString		*systemIdentifier; \

/* 'elementName' is the element an attribute declaration is for, and
 * 'content' the part of a declaration after its name that no other
 * variable holds (an element's content model, an attribute's type and
 * default).
 */
#define GS_NSXMLDTDNode_IVARS SUPERIVARS(GS_NSXMLNode_IVARS) \
  NSUInteger		DTDKind; \
  NSString		*publicIdentifier; \
  NSString		*systemIdentifier; \
  NSString		*notation; \
  NSString		*elementName; \
  NSString		*content; \

#define GS_NSXMLElement_IVARS SUPERIVARS(GS_NSXMLNode_IVARS) \
  NSMutableArray	*attributeNodes; \
  NSMutableArray	*namespaceNodes; \


#import "Foundation/NSArray.h"
#import "Foundation/NSData.h"
#import "Foundation/NSDebug.h"
#import "Foundation/NSDictionary.h"
#import "Foundation/NSEnumerator.h"
#import "Foundation/NSException.h"
#import "Foundation/NSString.h"
#import "Foundation/NSURL.h"
#import "Foundation/NSXMLNode.h"
#import "Foundation/NSXMLDocument.h"
#import "Foundation/NSXMLDTDNode.h"
#import "Foundation/NSXMLDTD.h"
#import "Foundation/NSXMLElement.h"

@class	NSMutableString;

/* What the classes of the tree ask of one another.
 */
@interface NSXMLNode (Private)
/* Appends the text an element's string value takes from the receiver.
 */
- (void) _appendStringValueToString: (NSMutableString*)string;
/* Whether the receiver may hold aNode as a child.
 */
- (BOOL) _acceptsChild: (NSXMLNode*)aNode;
/* The kinds of node that may hold children keep them here.
 */
- (void) _insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index;
- (void) _removeChildAtIndex: (NSUInteger)index;
- (void) _setChildren: (NSArray*)nodes;
/* Unlinks child from the receiver.
 */
- (void) _detachChild: (NSXMLNode*)child;
/* The options the receiver was made or parsed with.
 */
- (NSUInteger) _options;
- (void) _setOptions: (NSUInteger)theOptions;
/* Sets the parent of a node being linked into or out of a tree.
 */
- (void) _setParent: (NSXMLNode*)aNode;
/* The receiver's step in an XPath from its root.
 */
- (NSString*) _XPathStep;
@end

@interface NSXMLElement (Private)
/* Adds attribute without checks: the reader of a parsed document uses it.
 */
- (void) _appendAttribute: (NSXMLNode*)attribute;
- (void) _appendNamespace: (NSXMLNode*)aNamespace;
/* The namespace URI bound to prefix at the receiver, or nil.
 */
- (NSString*) _URIForPrefix: (NSString*)prefix;
/* Each element of the receiver's subtree that has no URI of its own keeps
 * the one it has in the tree: an element taken out of a tree keeps its
 * namespace, as one put into a tree takes the namespace it is put in.
 */
- (void) _keepURIs;
@end

@interface NSXMLDocument (Private)
- (NSString*) _versionString;
- (void) _setVersionString: (NSString*)aString;
/* 1 for a standalone document, 0 for one that is not, -1 if not said.
 */
- (NSInteger) _standaloneValue;
- (void) _setStandaloneValue: (NSInteger)value;
@end

@interface NSXMLDTD (Private)
- (NSXMLDTDNode*) _declarationOfKind: (NSXMLNodeKind)theKind
				name: (NSString*)name
			 elementName: (NSString*)elementName;
@end

@interface NSXMLDTDNode (Private)
- (NSString*) _elementName;
- (void) _setElementName: (NSString*)aName;
- (NSString*) _content;
- (void) _setContent: (NSString*)aString;
@end

/* The interfacer to libxml2: it parses XML into NSXML nodes, and writes,
 * and runs XPath, XSLT, validation and canonicalization on, a temporary
 * libxml2 copy of an NSXML tree.  Built without libxml2, each of these fails.
 */
@interface GSXMLLibxml : NSObject
+ (BOOL) readData: (NSData*)data
	  options: (NSUInteger)mask
     intoDocument: (NSXMLDocument*)document
	    error: (NSError**)error;
+ (BOOL) readDTDData: (NSData*)data
	     options: (NSUInteger)mask
	     intoDTD: (NSXMLDTD*)dtd
	       error: (NSError**)error;
+ (NSXMLDTDNode*) DTDNodeWithXMLString: (NSString*)string;
+ (NSString*) XMLStringForNode: (NSXMLNode*)node options: (NSUInteger)options;
+ (NSData*) XMLDataForDocument: (NSXMLDocument*)document
		       options: (NSUInteger)options;
+ (NSArray*) objectsForXPath: (NSString*)xpath
		     context: (NSXMLNode*)node
		   constants: (NSDictionary*)constants
		   nodesOnly: (BOOL)nodesOnly
		       error: (NSError**)error;
+ (NSString*) canonicalXMLStringForNode: (NSXMLNode*)node
			       comments: (BOOL)comments;
+ (id) objectByApplyingXSLT: (NSData*)xslt
		  arguments: (NSDictionary*)arguments
		 toDocument: (NSXMLDocument*)document
		      error: (NSError**)error;
+ (BOOL) validateDocument: (NSXMLDocument*)document
		    error: (NSError**)error;
@end

#endif	/* _INCLUDED_NSXMLPRIVATE_H */
