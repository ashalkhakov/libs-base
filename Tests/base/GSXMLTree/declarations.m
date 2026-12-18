#import "Testing.h"
#import "GNUstepBase/GSConfig.h"
#if GS_USE_LIBXML
#include <string.h>
#include <libxml/tree.h>
#include <libxml/parser.h>
#include <libxml/valid.h>
#include <libxml/entities.h>
#include <libxml/xmlwriter.h>
#define	X(s)	((const xmlChar *)(s))

static int	errors = 0;

static void
countError(void *context, xmlErrorPtr error)
{
  errors++;
}

static NSString *
written(int notation)
{
  xmlBufferPtr		b = xmlBufferCreate();
  xmlTextWriterPtr	w = xmlNewTextWriterMemory(b, 0);
  NSString		*s;

  if (notation)
    {
      xmlTextWriterWriteDTDNotation(w, X("n"), NULL, X("n.txt"));
    }
  else
    {
      xmlTextWriterWriteDTDElement(w, X("a"), X("(b|c)*"));
    }
  xmlFreeTextWriter(w);
  s = [NSString stringWithUTF8String: (const char *)xmlBufferContent(b)];
  xmlBufferFree(b);
  return s;
}
#endif

int main()
{
  START_SET("libxml2 DTDs as GSXMLTree uses them")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  xmlDocPtr		doc;
  xmlDtdPtr		dtd;
  xmlEntityPtr		ent;
  xmlElementPtr		el;
  xmlAttributePtr	a;
  xmlElementContentPtr	content;
  xmlHashTablePtr	table;

  xmlSetStructuredErrorFunc(NULL, (xmlStructuredErrorFunc)countError);
  doc = xmlNewDoc(X("1.0"));
  dtd = xmlCreateIntSubset(doc, X("r"), NULL, NULL);

  ent = xmlAddDocEntity(doc, X("e"), XML_INTERNAL_GENERAL_ENTITY, NULL, NULL,
    X("v"));
  PASS(ent != NULL && xmlGetDocEntity(doc, X("e")) == ent
    && dtd->children == (xmlNodePtr)ent,
    "xmlAddDocEntity() hashes and links the declaration")
  xmlUnlinkNode((xmlNodePtr)ent);
  PASS(xmlGetDocEntity(doc, X("e")) == NULL && dtd->children == NULL,
    "unlinkDeclaration: xmlUnlinkNode() takes an entity declaration out of"
    " its DTD's table too")
  table = xmlHashCreate(1);
  xmlHashAddEntry(table, X("x"), ent);
  xmlFreeEntitiesTable(table);

  a = xmlAddAttributeDecl(NULL, dtd, X("u"), X("x"), NULL,
    XML_ATTRIBUTE_CDATA, XML_ATTRIBUTE_IMPLIED, NULL, NULL);
  el = xmlHashLookup2(dtd->elements, X("u"), NULL);
  PASS(el != NULL && el->etype == XML_ELEMENT_TYPE_UNDEFINED
    && el->parent == NULL && el->attributes == a,
    "hashDeclaration: an attribute of an undeclared element puts an undefined"
    " element declaration, unlinked, in the table")
  errors = 0;
  el = xmlAddElementDecl(NULL, dtd, X("u"), XML_ELEMENT_TYPE_EMPTY, NULL);
  PASS(el != NULL && el->etype == XML_ELEMENT_TYPE_EMPTY
    && el->attributes == a && errors == 0,
    "xmlAddElementDecl() then fills that declaration in")
  a = xmlAddAttributeDecl(NULL, dtd, X("u"), X("y"), NULL,
    XML_ATTRIBUTE_CDATA, XML_ATTRIBUTE_IMPLIED, NULL, NULL);
  PASS(el->attributes != NULL && el->attributes != a
    && el->attributes->nexth == a && a->nexth == NULL,
    "unhashDeclaration: xmlAddAttributeDecl() chains an attribute's"
    " declaration after the first of its element's")

  PASS(xmlAddElementDecl(NULL, dtd, X("u"), XML_ELEMENT_TYPE_EMPTY, NULL)
    == NULL,
    "GSXMLAddDeclaration: xmlAddElementDecl() adds no element declared twice")
  errors = 0;
  PASS(xmlAddNotationDecl(NULL, dtd, X("n"), NULL, X("n.txt")) != NULL
    && errors == 0, "xmlAddNotationDecl() adds a notation")
  PASS(xmlAddNotationDecl(NULL, dtd, X("n"), NULL, X("n.txt")) == NULL,
    "hashDeclaration: xmlAddNotationDecl() adds no notation declared twice")
  PASS(dtd->notations != NULL && dtd->children != NULL
    && dtd->last->type != XML_NOTATION_NODE,
    "GSXMLAddNotationNodes: a notation is in the table, not among the"
    " DTD's children")

  content = xmlNewDocElementContent(NULL, X("x"),
    XML_ELEMENT_CONTENT_ELEMENT);
  PASS(content != NULL && xmlStrEqual(content->name, X("x"))
    && content->prefix == NULL && content->ocur == XML_ELEMENT_CONTENT_ONCE
    && content->c1 == NULL && content->c2 == NULL && content->parent == NULL,
    "copyContent: xmlNewDocElementContent() sets an element's name, leaving"
    " the links to the caller")
  xmlFreeDocElementContent(NULL, content);

  ent = xmlGetPredefinedEntity(X("lt"));
  PASS(ent != NULL && ent->etype == XML_INTERNAL_PREDEFINED_ENTITY
    && xmlStrEqual(ent->content, X("<")),
    "NSXMLDTD: xmlGetPredefinedEntity() gives the predefined entities")

  PASS_EQUAL(written(0), @"<!ELEMENT a (b|c)*>",
    "GSXMLSetDeclarationValue: xmlTextWriterWriteDTDElement() writes an"
    " element declaration")
  PASS_EQUAL(written(1), @"<!NOTATION n SYSTEM \"n.txt\">",
    "GSXMLDeclarationString: xmlTextWriterWriteDTDNotation() writes a"
    " notation declaration")

  xmlFreeDoc(doc);
  xmlSetStructuredErrorFunc(NULL, NULL);
  [arp release];
#endif
  END_SET("libxml2 DTDs as GSXMLTree uses them")
  return 0;
}
