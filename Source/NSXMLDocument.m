/* Implementation for NSXMLDocument for GNUStep
   Copyright (C) 2008 Free Software Foundation, Inc.

   Written by:  Richard Frith-Macdonald <rfm@gnu.org>
   Written by:  Gregory John Casamento <greg.casamento@gmail.com>
   Created/Modified: September 2008,2012
      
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

#define GSInternal	NSXMLDocumentInternal

#import "NSXMLPrivate.h"
#import "GSInternal.h"

GS_PRIVATE_INTERNAL(NSXMLDocument)

#import "Foundation/NSXMLParser.h"
#import "Foundation/NSCharacterSet.h"
#import "Foundation/NSError.h"
#import "GNUstepBase/GSMime.h"

static NSString *
doctypeString(xmlDtdPtr dtd)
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
      xmlNodePtr	cur;
      BOOL		any = NO;

      xmlTextWriterStartDTD(w,
	(dtd->name != NULL && *dtd->name) ? dtd->name : (const xmlChar *)"x",
	dtd->ExternalID, (dtd->ExternalID != NULL || dtd->SystemID != NULL)
	? ((dtd->SystemID == NULL) ? (const xmlChar *)"" : dtd->SystemID)
	: NULL);
      for (cur = dtd->children; cur != NULL; cur = cur->next)
	{
	  NSString	*d = GSXMLDeclarationString(cur);

	  if ([d length] > 0)
	    {
	      xmlTextWriterWriteRaw(w, (const xmlChar *)"\n    ");
	      xmlTextWriterWriteRaw(w, XMLSTRING(d));
	      any = YES;
	    }
	}
      if (any)
	{
	  xmlTextWriterWriteRaw(w, (const xmlChar *)"\n");
	}
      xmlTextWriterEndDTD(w);
      xmlFreeTextWriter(w);
      result = StringFromXMLString(xmlBufferContent(buffer),
	xmlBufferLength(buffer));
    }
  xmlBufferFree(buffer);
  return result;
}

static void
saveText(xmlSaveCtxtPtr ctxt, xmlDocPtr doc, NSString *content, BOOL raw)
{
  xmlNodePtr	t = xmlNewDocText(doc, XMLSTRING(content));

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

static NSData *
declarationData(xmlDocPtr source, const char *encoding, NSStringEncoding enc)
{
  xmlDocPtr		d;
  xmlBufferPtr		buffer;
  xmlSaveCtxtPtr	ctxt;
  NSData		*result = nil;
  int			saveOptions = 0;

  d = xmlNewDoc((source->version == NULL)
    ? (const xmlChar *)"1.0" : source->version);
  buffer = xmlBufferCreate();
  if (d != NULL && buffer != NULL)
    {
      if (source->encoding != NULL)
	{
	  d->encoding = xmlStrdup(source->encoding);
	}
      d->standalone = (source->standalone == 1) ? 1 : -1;
#if LIBXML_VERSION >= 20702
      saveOptions |= XML_SAVE_AS_XML;
#endif
      ctxt = xmlSaveToBuffer(buffer, encoding, saveOptions);
      if (ctxt != NULL)
	{
	  xmlSaveDoc(ctxt, d);
	  if (xmlSaveClose(ctxt) >= 0)
	    {
	      NSData	*newline = [@"\n" dataUsingEncoding: enc];

	      result = [NSData dataWithBytes: xmlBufferContent(buffer)
				      length: xmlBufferLength(buffer)];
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

static void
quietParserError(void *userData, xmlErrorPtr error)
{
}

static void
quietValidityMessage(void *userData, const char *message, ...)
{
}

static NSError *
parserError(xmlErrorPtr err, NSString *fallback)
{
  NSString	*message = fallback;
  NSInteger	code = 0;

  if (err != NULL && err->code != 0)
    {
      code = err->code;
      if (err->message != NULL)
	{
	  message = [NSString stringWithFormat: @"Line %d: %@", err->line,
	    [StringFromXMLStringPtr((const xmlChar *)err->message)
	      stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]]];
	}
    }
  return [NSError errorWithDomain: NSXMLParserErrorDomain
			     code: code
			 userInfo: [NSDictionary dictionaryWithObject: message
			   forKey: NSLocalizedDescriptionKey]];
}

static void
joinParsedText(xmlNodePtr node, BOOL preserveCDATA)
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
	  joinParsedText(cur, preserveCDATA);
	}
      cur = next;
    }
}

static NSStringEncoding
encodingOf(NSString *charset)
{
  NSStringEncoding	enc = 0;

  if (charset != nil)
    {
      enc = [GSMimeDocument encodingFromCharset: charset];
    }
  return (enc == 0) ? NSUTF8StringEncoding : enc;
}

@implementation	NSXMLDocument

+ (Class) replacementClassForClass: (Class)cls
{
  return cls;
}

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL)
    {
      RELEASE(internal->MIMEType);
    }
  DEALLOC
}

- (NSString*) characterEncoding
{
  if (internal->node.doc->encoding)
    return StringFromXMLStringPtr(internal->node.doc->encoding);
  else
    return nil;
}

- (NSXMLDocumentContentKind) documentContentKind
{
  return internal->contentKind;
}

- (NSXMLDTD*) DTD
{
  xmlDtdPtr dtd = xmlGetIntSubset(internal->node.doc);
  return (NSXMLDTD *)[NSXMLNode _objectForNode: (xmlNodePtr)dtd];
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLDocument);
}

- (id) init
{
  return [self initWithKind: NSXMLDocumentKind options: 0];
}

- (id) initWithContentsOfURL: (NSURL*)url
                     options: (NSUInteger)mask
                       error: (NSError**)error
{
  NSData	*data;
  NSXMLDocument	*doc;

  data = [NSData dataWithContentsOfURL: url];
  doc = [self initWithData: data options: mask error: error];
  [doc setURI: [url absoluteString]];
  return doc;
}

- (id) initWithData: (NSData*)data
            options: (NSUInteger)mask
              error: (NSError**)error
{
  // Check for nil data and throw an exception 
  if (nil == data)
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
		  format: @"[NSXMLDocument-%@] nil argument",
		   NSStringFromSelector(_cmd)];
    }
  if (![data isKindOfClass: [NSData class]])
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
		  format: @"[NSXMLDocument-%@] non data argument",
		   NSStringFromSelector(_cmd)];
    }

  if ((self = [self initWithKind: NSXMLDocumentKind options: 0]) != nil)
    {
      int xmlOptions = XML_PARSE_NOERROR | XML_PARSE_NOWARNING;
      xmlDocPtr doc = NULL;
      xmlParserCtxtPtr ctxt;

      if (0 == (mask & NSXMLNodePreserveWhitespace))
        {
          xmlOptions |= XML_PARSE_NOBLANKS;
        }
      if (0 == (mask & NSXMLNodePreserveCDATA))
        {
          xmlOptions |= XML_PARSE_NOCDATA;
        }
      if (mask & NSXMLNodeLoadExternalEntitiesAlways)
        {
          xmlOptions |= XML_PARSE_NOENT | XML_PARSE_DTDLOAD;
        }
      else
        {
          xmlOptions |= XML_PARSE_NONET;
        }
      if (mask & NSXMLDocumentValidate)
        {
          xmlOptions |= XML_PARSE_DTDLOAD;
        }

      if ([data length] == 0)
        {
          DESTROY(self);
          if (error != NULL)
            {
              *error = [NSError errorWithDomain: NSXMLParserErrorDomain
                code: XML_ERR_DOCUMENT_EMPTY
                userInfo: [NSDictionary dictionaryWithObject:
                  @"zero length data" forKey: NSLocalizedDescriptionKey]];
            }
          return nil;
        }
      ctxt = xmlNewParserCtxt();
      if (ctxt == NULL)
        {
          DESTROY(self);
          return nil;
        }
      ctxt->sax->serror = (xmlStructuredErrorFunc)quietParserError;
      if (mask & NSXMLNodePreserveWhitespace)
        {
          ctxt->keepBlanks = 1;
          ctxt->sax->ignorableWhitespace = ctxt->sax->characters;
        }
      doc = xmlCtxtReadMemory(ctxt, [data bytes], (int)[data length],
        NULL, NULL, xmlOptions);
      if (doc == NULL || !ctxt->wellFormed || !ctxt->nsWellFormed)
	{
          if (error != NULL)
            {
              *error = parserError(&ctxt->lastError, @"unable to parse XML");
            }
          if (doc != NULL)
            {
              xmlFreeDoc(doc);
            }
          xmlFreeParserCtxt(ctxt);
          DESTROY(self);
          return nil;
	}
      xmlFreeParserCtxt(ctxt);
      joinParsedText((xmlNodePtr)doc, (mask & NSXMLNodePreserveCDATA) ? YES : NO);

      if (doc->encoding == NULL)
        {
          doc->encoding = xmlStrdup((const xmlChar *)"UTF-8");
        }
      if (doc->intSubset != NULL)
        {
          GSXMLAddNotationNodes(doc->intSubset, doc->intSubset);
        }
      GSXMLFreeDocument((xmlDocPtr)internal->node.doc);
      [self _setNode: doc];

      if (mask & NSXMLDocumentValidate)
        {
          [self validateAndReturnError: error];
        }
    }

  return self;
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  if (NSXMLDocumentKind == theKind)
    {
      self = [super initWithKind: theKind options: theOptions];
    }
  else
    {
      RELEASE(self);
      /* This cast is here to keep clang quite that expects an init* method to 
       * return an object of the same class, which is not true here.
       */
      self = (NSXMLDocument*)[[NSXMLNode alloc] initWithKind: theKind
                                                     options: theOptions];
    }
  return self;
}

- (id) initWithRootElement: (NSXMLElement*)element
{
  self = [self initWithKind: NSXMLDocumentKind options: 0];
  if (self != nil)
    {
      NS_DURING
        [self setRootElement: (NSXMLNode*)element];
      NS_HANDLER
	RELEASE(self);
	[localException raise];
      NS_ENDHANDLER
    }
  return self;
}

- (id) initWithXMLString: (NSString*)string
                 options: (NSUInteger)mask
                   error: (NSError**)error
{
  if (nil == string)
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
                  format: @"[NSXMLDocument-%@] nil argument",
                   NSStringFromSelector(_cmd)];
    }
  if (NO == [string isKindOfClass: [NSString class]])
    {
      DESTROY(self);
      [NSException raise: NSInvalidArgumentException
		  format: @"[NSXMLDocument-%@] invalid argument",
                   NSStringFromSelector(_cmd)];
    }
  return [self initWithData: [string dataUsingEncoding: NSUTF8StringEncoding]
                    options: mask
                      error: error];
}

- (BOOL) isStandalone
{
  return (internal->node.doc->standalone == 1);
}

- (NSString*) MIMEType
{
  return internal->MIMEType;
}

- (NSXMLElement*) rootElement
{
  xmlNodePtr rootElem = xmlDocGetRootElement(internal->node.doc);
  return (NSXMLElement *)[NSXMLNode _objectForNode: rootElem];
}

- (void) setCharacterEncoding: (NSString*)encoding
{
  if (internal->node.doc->encoding != NULL)
    {
      xmlFree((xmlChar *)internal->node.doc->encoding);
    }
  internal->node.doc->encoding = XMLStringCopy(encoding);
}

- (void) setDocumentContentKind: (NSXMLDocumentContentKind)theContentKind
{
  internal->contentKind = theContentKind;
}

- (void) setDTD: (NSXMLDTD*)documentTypeDeclaration
{
  xmlDocPtr	doc = internal->node.doc;

  if (doc->intSubset != NULL
    && (xmlNodePtr)doc->intSubset == [documentTypeDeclaration _node])
    {
      return;
    }
  RETAIN(documentTypeDeclaration);
  [[self DTD] detach];
  if (doc->intSubset != NULL)
    {
      GSXMLFreeDTD(doc->intSubset);
    }
  if (documentTypeDeclaration != nil)
    {
      [documentTypeDeclaration detach];
      [documentTypeDeclaration _moveDTDToDocument: doc];
      [self _addSubNode: documentTypeDeclaration];
    }
  RELEASE(documentTypeDeclaration);
}

- (void) setMIMEType: (NSString*)theMIMEType
{
  ASSIGNCOPY(internal->MIMEType, theMIMEType);
}

- (void) setRootElement: (NSXMLNode*)root
{
  if (root == nil)
    {
      return;
    }
  if (root == [self rootElement])
    {
      return;
    }
  if ([root parent] != nil)
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"%@ cannot be used as root of %@", 
		   root, 
		   self];
    }
  [[self rootElement] detach];
  [self addChild: root];
}

- (void) setStandalone: (BOOL)standalone
{
  internal->node.doc->standalone = standalone;
}

- (void) setURI: (NSString*)URI
{
  xmlDocPtr theNode = internal->node.doc;

  if (theNode->URL != NULL)
    {
      xmlFree((xmlChar *)theNode->URL);
    }
  theNode->URL = XMLStringCopy(URI);
}

- (NSString*) URI
{
  xmlDocPtr theNode = internal->node.doc;

  if (theNode->URL)
    {
      return StringFromXMLStringPtr(theNode->URL);
    }
  else
    {
      return nil;
    }
}

- (void) setVersion: (NSString*)version
{
  if (version == nil)
    {
      xmlDocPtr theNode = internal->node.doc;

      if (theNode->version != NULL)
        {
          xmlFree((xmlChar *)theNode->version);
          theNode->version = NULL;
        }
    }
  else if ([version isEqualToString: @"1.0"] || [version isEqualToString: @"1.1"])
    {
      xmlDocPtr theNode = internal->node.doc;
  
      if (theNode->version != NULL)
        {
          xmlFree((xmlChar *)theNode->version);
        }
      theNode->version = XMLStringCopy(version);
    }
  else
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"Bad XML version (%@)", version];
    }
}

- (NSString*) version
{
  xmlDocPtr theNode = internal->node.doc;

  if (theNode->version)
    return StringFromXMLStringPtr(theNode->version);
  else
    return nil;
}

- (void) insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  if (nil == child)
    {
      return;
    }
  switch ([child kind])
    {
      case NSXMLElementKind:
	if ([self rootElement] != nil)
	  {
	    [NSException raise: NSInternalInconsistencyException
			format: @"[NSXMLDocument-%@] a document has one root element",
	      NSStringFromSelector(_cmd)];
	  }
	break;
      case NSXMLCommentKind:
      case NSXMLProcessingInstructionKind:
	break;
      default:
	[NSException raise: NSInternalInconsistencyException
		    format: @"[NSXMLDocument-%@] a document takes no %@ child",
	  NSStringFromSelector(_cmd), child];
    }
  if (index > [self childCount])
    {
      [NSException raise: NSRangeException
		  format: @"[NSXMLDocument-%@] index %lu out of range",
	NSStringFromSelector(_cmd), (unsigned long)index];
    }
  if (nil != [child parent])
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"[NSXMLDocument-%@] the child has a parent",
	NSStringFromSelector(_cmd)];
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
  NSXMLNode	*old = [self childAtIndex: index];

  if (theNode == old)
    {
      return;
    }
  if ([theNode kind] == NSXMLElementKind && [old kind] == NSXMLElementKind)
    {
      RETAIN(old);
      [self removeChildAtIndex: index];
      NS_DURING
	[self insertChild: theNode atIndex: index];
      NS_HANDLER
	[self _insertChild: old atIndex: index];
	RELEASE(old);
	[localException raise];
      NS_ENDHANDLER
      RELEASE(old);
      return;
    }
  [self insertChild: theNode atIndex: index];
  [self removeChildAtIndex: index + 1];
}

- (NSData*) XMLData
{ 
  return [self XMLDataWithOptions: NSXMLNodeOptionsNone]; 
}

- (NSData *) XMLDataWithOptions: (NSUInteger)theOptions
{
  xmlDocPtr		source = internal->node.doc;
  NSString		*charset = [self characterEncoding];
  const char		*encoding = (charset == nil) ? NULL : [charset UTF8String];
  NSStringEncoding	enc = encodingOf(charset);
  BOOL			pretty = (theOptions & NSXMLNodePrettyPrint) ? YES : NO;
  BOOL			declaration;
  NSMutableData		*result = [NSMutableData data];
  NSEnumerator		*e;
  NSXMLNode		*child;
  xmlDocPtr		out;
  xmlBufferPtr		buffer;
  xmlSaveCtxtPtr	ctxt = NULL;
  xmlNodePtr		cur;
  int			saveOptions = XML_SAVE_NO_DECL;

  declaration = (source->version != NULL || source->encoding != NULL
    || source->standalone == 1) ? YES : NO;
  if (declaration)
    {
      NSData	*d = declarationData(source, encoding, enc);

      if (d == nil)
	{
	  return nil;
	}
      [result appendData: d];
    }
  out = GSXMLNewOutputDocument();
  e = [[self children] objectEnumerator];
  while ((child = [e nextObject]) != nil)
    {
      GSXMLOutputNode(child, out, (xmlNodePtr)out, theOptions);
    }
#if LIBXML_VERSION >= 20702
  saveOptions |= XML_SAVE_AS_XML;
#endif
  buffer = xmlBufferCreate();
  if (buffer != NULL)
    {
      ctxt = xmlSaveToBuffer(buffer,
	(encoding == NULL) ? "UTF-8" : encoding, saveOptions);
    }
  if (ctxt == NULL)
    {
      if (buffer != NULL)
	{
	  xmlBufferFree(buffer);
	}
      xmlFreeDoc(out);
      return nil;
    }
  if (source->intSubset != NULL)
    {
      if (declaration)
	{
	  saveText(ctxt, out, @"\n", NO);
	}
      saveText(ctxt, out, doctypeString(source->intSubset), YES);
      saveText(ctxt, out, @"\n", NO);
    }
  for (cur = out->children; cur != NULL; cur = cur->next)
    {
      if (pretty)
	{
	  saveText(ctxt, out, @"\n", NO);
	}
      xmlSaveTree(ctxt, cur);
    }
  if (xmlSaveClose(ctxt) >= 0)
    {
      [result appendBytes: xmlBufferContent(buffer)
		   length: xmlBufferLength(buffer)];
    }
  else
    {
      result = nil;
    }
  xmlBufferFree(buffer);
  xmlFreeDoc(out);
  return result;
}

- (NSString*) XMLStringWithOptions: (NSUInteger)theOptions
{
  NSData	*data = [self XMLDataWithOptions: theOptions];
  NSString	*s;

  s = [[NSString alloc] initWithData: data
			    encoding: encodingOf([self characterEncoding])];
  if (s == nil)
    {
      s = [[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding];
    }
  return AUTORELEASE(s);
}

- (id) objectByApplyingXSLT: (NSData*)xslt
                  arguments: (NSDictionary*)arguments
                      error: (NSError**)error
{
#ifdef HAVE_LIBXSLT
  xmlChar **params = NULL;
  xmlDocPtr stylesheetDoc = xmlReadMemory([xslt bytes], [xslt length],
                                          NULL, NULL, XML_PARSE_NOERROR | XML_PARSE_NONET);
  xsltStylesheetPtr stylesheet = xsltParseStylesheetDoc(stylesheetDoc);
  xmlDocPtr resultDoc = NULL;
 
  // Iterate over the keys and put them into params...
  if (arguments != nil)
    {
      NSEnumerator *en = [arguments keyEnumerator];
      NSString *key = nil;
      NSUInteger index = 0;
      int count = [[arguments allKeys] count];

      params = NSZoneCalloc([self zone], ((count + 1) * 2), sizeof(xmlChar *));
      while ((key = [en nextObject]) != nil)
	{
	  params[index] = (xmlChar *)XMLSTRING(key);
	  params[index + 1]
            = (xmlChar *)XMLSTRING([arguments objectForKey: key]);
	  index += 2;
	}
      params[index] = NULL;
      params[index + 1] = NULL;
    }

  // Apply the stylesheet and get the result...
  resultDoc = xsltApplyStylesheet(stylesheet, internal->node.doc,
                                  (const char **)params);
  
  // Cleanup...  xsltParseStylesheetDoc() took ownership of stylesheetDoc, so
  // xsltFreeStylesheet() frees it too; freeing it again here was a double free.
  // xsltCleanupGlobals()/xmlCleanupParser() tear down process-global library
  // state and must not be called from a library while documents are still live.
  xsltFreeStylesheet(stylesheet);
  NSZoneFree([self zone], params);

  return [NSXMLNode _objectForNode: (xmlNodePtr)resultDoc];
#else /* HAVE_LIBXSLT */ 
  return nil;
#endif /* HAVE_LIBXSLT */
}

- (id) objectByApplyingXSLTString: (NSString*)xslt
                        arguments: (NSDictionary*)arguments
                            error: (NSError**)error
{
  NSData *data =  [xslt dataUsingEncoding: NSUTF8StringEncoding];
  NSXMLDocument *result = [self objectByApplyingXSLT: data
                                           arguments: arguments
                                               error: error];
  return result;
}

- (id) objectByApplyingXSLTAtURL: (NSURL*)xsltURL
                       arguments: (NSDictionary*)arguments
                           error: (NSError**)error
{
  NSData *data = [NSData dataWithContentsOfURL: xsltURL];
  NSXMLDocument *result = [self objectByApplyingXSLT: data
                                           arguments: arguments
                                               error: error];
  return result;
}

- (BOOL) validateAndReturnError: (NSError**)error
{
  xmlValidCtxtPtr	ctxt = xmlNewValidCtxt();
  BOOL			result;

  if (ctxt == NULL)
    {
      return NO;
    }
  ctxt->error = quietValidityMessage;
  ctxt->warning = quietValidityMessage;
  xmlResetLastError();
  result = xmlValidateDocument(ctxt, internal->node.doc) ? YES : NO;
  xmlFreeValidCtxt(ctxt);
  if (!result && error != NULL)
    {
      *error = parserError(xmlGetLastError(), @"the document is not valid");
    }
  return result;
}

- (id) copyWithZone: (NSZone *)zone
{
  NSXMLDocument *c = (NSXMLDocument*)[super copyWithZone: zone];

  [c setMIMEType: [self MIMEType]];
  // the intSubset is copied by libxml2
  //[c setDTD: [self DTD]];
  [c setDocumentContentKind: [self documentContentKind]];
  return c;
}

- (BOOL) isEqual: (id)other
{
  if (self == other)
    {
      return YES;
    }
  // FIXME
  return [[self rootElement] isEqual: [other rootElement]];
}
@end

#else /* HAVE_LIBXML */

#import "Foundation/NSXMLDocument.h"

@implementation	NSXMLDocument

+ (Class) replacementClassForClass: (Class)cls
{
  return cls;
}

- (NSString*) characterEncoding
{
  return [self notImplemented: _cmd];
}

- (NSXMLDocumentContentKind) documentContentKind
{
  return 0;
}

- (NSXMLDTD*) DTD
{
  return [self notImplemented: _cmd];
}

- (id) init
{
  return [super init];
}

- (id) initWithContentsOfURL: (NSURL*)url
                     options: (NSUInteger)mask
                       error: (NSError**)error
{
  return [self init];
}

- (id) initWithData: (NSData*)data
            options: (NSUInteger)mask
              error: (NSError**)error
{
  return [self init];
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  return [self init];
}

- (id) initWithRootElement: (NSXMLElement*)element
{
  return [self init];
}

- (id) initWithXMLString: (NSString*)string
                 options: (NSUInteger)mask
                   error: (NSError**)error
{
  return [self init];
}

- (BOOL) isStandalone
{
  return NO;
}

- (NSString*) MIMEType
{
  return [self notImplemented: _cmd];
}

- (NSXMLElement*) rootElement
{
  return [self notImplemented: _cmd];
}

- (void) setCharacterEncoding: (NSString*)encoding
{
  [self notImplemented: _cmd];
}

- (void) setDocumentContentKind: (NSXMLDocumentContentKind)theContentKind
{
  [self notImplemented: _cmd];
}

- (void) setDTD: (NSXMLDTD*)documentTypeDeclaration
{
  [self notImplemented: _cmd];
}

- (void) setMIMEType: (NSString*)theMIMEType
{
  [self notImplemented: _cmd];
}

- (void) setRootElement: (NSXMLNode*)root
{
  [self notImplemented: _cmd];
}

- (void) setStandalone: (BOOL)standalone
{
  [self notImplemented: _cmd];
}

- (void) setURI: (NSString*)URI
{
  [self notImplemented: _cmd];
}

- (NSString*) URI
{
  return [self notImplemented: _cmd];
}

- (void) setVersion: (NSString*)version
{
  [self notImplemented: _cmd];
}

- (NSString*) version
{
  return [self notImplemented: _cmd];
}

- (void) insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  [self notImplemented: _cmd];
}

- (void) insertChildren: (NSArray*)children atIndex: (NSUInteger)index
{
  [self notImplemented: _cmd];
}

- (void) removeChildAtIndex: (NSUInteger)index
{
  [self notImplemented: _cmd];
}

- (void) setChildren: (NSArray*)children
{
  [self notImplemented: _cmd];
}
 
- (void) addChild: (NSXMLNode*)child
{
  [self notImplemented: _cmd];
}
 
- (void) replaceChildAtIndex: (NSUInteger)index withNode: (NSXMLNode*)theNode
{
  [self notImplemented: _cmd];
}

- (NSData*) XMLData
{ 
  return [self notImplemented: _cmd];
}

- (NSData *) XMLDataWithOptions: (NSUInteger)theOptions
{
  return [self notImplemented: _cmd];
}

- (id) objectByApplyingXSLT: (NSData*)xslt
                  arguments: (NSDictionary*)arguments
                      error: (NSError**)error
{
  return [self notImplemented: _cmd];
}

- (id) objectByApplyingXSLTString: (NSString*)xslt
                        arguments: (NSDictionary*)arguments
                            error: (NSError**)error
{
  return [self notImplemented: _cmd];
}

- (id) objectByApplyingXSLTAtURL: (NSURL*)xsltURL
                       arguments: (NSDictionary*)arguments
                           error: (NSError**)error
{
  return [self notImplemented: _cmd];
}

- (BOOL) validateAndReturnError: (NSError**)error
{
  return NO;
}

- (id) copyWithZone: (NSZone *)zone
{
  return [self notImplemented: _cmd];
}

- (BOOL) isEqual: (id)other
{
  return NO;
}
@end

#endif /* HAVE_LIBXML */
