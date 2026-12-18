#import "Testing.h"
#import "GNUstepBase/GSConfig.h"
#if GS_USE_LIBXML
#include <string.h>
#include <libxml/tree.h>
#include <libxml/parser.h>
#include <libxml/valid.h>
#include <libxml/xmlmemory.h>
#define	X(s)	((const xmlChar *)(s))

static void
quiet(void *context, xmlErrorPtr error)
{
}

static int
parsedDTD(const char *s)
{
  xmlParserInputBufferPtr	in;
  xmlDtdPtr			dtd;

  in = xmlParserInputBufferCreateMem(s, (int)strlen(s),
    XML_CHAR_ENCODING_NONE);
  dtd = xmlIOParseDTD(NULL, in, XML_CHAR_ENCODING_NONE);
  xmlResetLastError();
  if (dtd == NULL)
    {
      return 0;
    }
  xmlFreeDtd(dtd);
  return 1;
}
#endif

int main()
{
#if GS_USE_LIBXML
  xmlMemSetup(xmlMemFree, xmlMemMalloc, xmlMemRealloc, xmlMemoryStrdup);
#endif
  START_SET("libxml2 frees as GSXMLTree uses it")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  int			base;
  xmlDocPtr		doc;
  xmlDtdPtr		dtd;
  xmlElementPtr		el;
  xmlEntityPtr		n;
  xmlHashTablePtr	table;

  xmlInitParser();
  xmlSetStructuredErrorFunc(NULL, (xmlStructuredErrorFunc)quiet);
  parsedDTD("<!ELEMENT a EMPTY>");
  base = xmlMemBlocks();

  doc = xmlNewDoc(X("1.0"));
  dtd = xmlCreateIntSubset(doc, X("r"), NULL, NULL);
  el = xmlAddElementDecl(NULL, dtd, X("e"), XML_ELEMENT_TYPE_EMPTY, NULL);
  xmlHashRemoveEntry2(dtd->elements, X("e"), NULL, NULL);
  xmlFreeDoc(doc);
  PASS(xmlMemBlocks() > base,
    "freeUnhashed: xmlFreeDtd() frees no declaration its tables do not hold")
  el->parent = NULL;
  el->doc = NULL;
  table = xmlHashCreate(1);
  xmlHashAddEntry(table, X("x"), el);
  xmlFreeElementTable(table);
  PASS(xmlMemBlocks() == base,
    "freeTableEntry: freeing a table of one declaration frees it")

  doc = xmlNewDoc(X("1.0"));
  dtd = xmlCreateIntSubset(doc, X("r"), NULL, NULL);
  n = (xmlEntityPtr)xmlMalloc(sizeof(xmlEntity));
  memset(n, 0, sizeof(xmlEntity));
  n->type = XML_NOTATION_NODE;
  n->name = xmlStrdup(X("n"));
  n->parent = dtd;
  n->doc = doc;
  dtd->children = (xmlNodePtr)n;
  dtd->last = (xmlNodePtr)n;
  xmlFreeDoc(doc);
#if LIBXML_VERSION >= 21300
  PASS(xmlMemBlocks() == base,
    "freeUnhashed: xmlFreeDtd() frees a notation node among its children")
#else
  PASS(xmlMemBlocks() > base,
    "freeUnhashed: xmlFreeDtd() frees no notation node among its children")
  xmlFree((xmlChar *)n->name);
  xmlFree(n);
#endif

  doc = xmlNewDoc(X("1.0"));
  doc->oldNs = (xmlNsPtr)xmlMalloc(sizeof(xmlNs));
  memset(doc->oldNs, 0, sizeof(xmlNs));
  doc->oldNs->type = XML_LOCAL_NAMESPACE;
  doc->oldNs->href = xmlStrdup(XML_XML_NAMESPACE);
  doc->oldNs->prefix = xmlStrdup(X("xml"));
  doc->oldNs->next = xmlNewNs(NULL, X("urn:p"), X("p"));
  xmlFreeDoc(doc);
  PASS(xmlMemBlocks() == base,
    "GSXMLKeepPlaceholders: xmlFreeDoc() frees every namespace of its oldNs")

  PASS(parsedDTD("<!ELEMENT a (b|c)*><!NOTATION n SYSTEM 'n.txt'>") == 1
    && xmlMemBlocks() == base,
    "GSXMLParseDTD: xmlIOParseDTD() frees its input with the DTD")
  PASS(parsedDTD("<!ELEMENT") == 0 && xmlMemBlocks() == base,
    "GSXMLParseDTD: xmlIOParseDTD() frees its input when the DTD does not"
    " parse")
  xmlSetStructuredErrorFunc(NULL, NULL);
#endif
  END_SET("libxml2 frees as GSXMLTree uses it")
  return 0;
}
