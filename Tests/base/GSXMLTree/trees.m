#import "Testing.h"
#import "GNUstepBase/GSConfig.h"
#if GS_USE_LIBXML
#include <string.h>
#include <libxml/tree.h>
#include <libxml/parser.h>
#include <libxml/valid.h>
#define	X(s)	((const xmlChar *)(s))
#endif

int main()
{
  START_SET("libxml2 trees as GSXMLTree uses them")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  const char	*s1 = "<r><c/></r>";
  const char	*s2 = "<!DOCTYPE a [<!ATTLIST a x CDATA #FIXED 'v'"
    " y CDATA 'w'>]><a/>";
  const char	*s3 = "<!DOCTYPE r [<!ENTITY e 'x'>]><r>a&e;b</r>";
  xmlDocPtr	doc;
  xmlDocPtr	copy;
  xmlDtdPtr	dtd;
  xmlNodePtr	root;
  xmlNodePtr	p;
  xmlNodePtr	c;
  xmlNodePtr	t1;
  xmlNodePtr	t2;
  xmlAttrPtr	a;
  xmlChar	*content;

  doc = xmlNewDoc(X("1.0"));
  xmlFree((xmlChar *)doc->version);
  doc->version = NULL;
  copy = (xmlDocPtr)xmlCopyNode((xmlNodePtr)doc, 1);
  PASS(copy->version != NULL && xmlStrEqual(copy->version, X("1.0")),
    "GSXMLCopyTree: xmlCopyNode() gives the copy of a document without a"
    " version the version 1.0")
  xmlFreeDoc(copy);
  xmlFreeDoc(doc);

  p = xmlNewNode(NULL, X("p"));
  t1 = xmlNewText(X("a"));
  xmlAddChild(p, t1);
  t2 = xmlNewText(X("b"));
  PASS(xmlAddChild(p, t2) == t1 && p->children == t1 && t1->next == NULL
    && xmlStrEqual(t1->content, X("ab")),
    "GSXMLInsertChild: xmlAddChild() merges a text node into the text before"
    " it, freeing it")
  t2 = xmlNewNode(NULL, X("e"));
  PASS(xmlAddPrevSibling(t1, t2) == t2 && p->children == t2
    && t2->next == t1 && t1->prev == t2 && t2->parent == p,
    "GSXMLInsertChild: xmlAddPrevSibling() links an element before the"
    " node given")
  xmlFreeNode(p);

  doc = xmlReadMemory(s1, (int)strlen(s1), NULL, NULL, 0);
  root = xmlDocGetRootElement(doc);
  c = root->children;
  xmlUnlinkNode(c);
  PASS(c->parent == NULL && c->doc == doc && root->children == NULL,
    "GSXMLDetachNode: xmlUnlinkNode() leaves the node in its document")
  PASS(doc->dict != NULL && xmlDictOwns(doc->dict, c->name) == 1,
    "setTreeDoc: a parsed document's names are in its dictionary")
  t1 = xmlNewDocNode(doc, NULL, X("n"), NULL);
  PASS(xmlDictOwns(doc->dict, t1->name) == 1,
    "setTreeDoc: a node made for a document with a dictionary has its name"
    " there")
  xmlFreeNode(t1);
  xmlFreeNode(c);
  dtd = xmlCreateIntSubset(doc, X("r"), NULL, NULL);
  PASS(doc->children == (xmlNodePtr)dtd && dtd->next == root
    && doc->intSubset == dtd,
    "_moveDTDToDocument: xmlCreateIntSubset() puts the DTD before the root")
  xmlFreeDoc(doc);

  p = xmlNewNode(NULL, X("p"));
  c = xmlNewChild(p, NULL, X("c"), NULL);
  doc = xmlNewDoc(X("1.0"));
  xmlSetTreeDoc(c, doc);
  PASS(c->doc == doc && p->doc == NULL,
    "ensure_oldNs: xmlSetTreeDoc() gives the document to the subtree, not"
    " to its ancestors")
  xmlSetTreeDoc(c, NULL);
  xmlFreeNode(p);
  xmlFreeDoc(doc);

  doc = xmlReadMemory(s2, (int)strlen(s2), NULL, NULL, 0);
  root = xmlDocGetRootElement(doc);
  a = xmlHasProp(root, X("x"));
  PASS(a != NULL && a->type == XML_ATTRIBUTE_DECL
    && ((xmlAttributePtr)a)->def == XML_ATTRIBUTE_FIXED,
    "GSXMLAddAttribute: xmlHasProp() gives the declaration of a #FIXED"
    " attribute the element lacks")
  a = xmlHasProp(root, X("y"));
  PASS(a != NULL && a->type == XML_ATTRIBUTE_DECL
    && ((xmlAttributePtr)a)->def == XML_ATTRIBUTE_NONE,
    "and of one with a default value")
  PASS(xmlHasProp(root, X("z")) == NULL, "and nothing for one undeclared")
  xmlFreeDoc(doc);

  doc = xmlReadMemory(s3, (int)strlen(s3), NULL, NULL, 0);
  root = xmlDocGetRootElement(doc);
  c = (root->children == NULL) ? NULL : root->children->next;
  content = (c == NULL) ? NULL : xmlNodeGetContent(c);
  PASS(c != NULL && c->type == XML_ENTITY_REF_NODE
    && xmlStrEqual(content, X("x"))
    && root->children->type == XML_TEXT_NODE
    && c->next != NULL && c->next->type == XML_TEXT_NODE,
    "GSXMLJoinParsedText: the parser keeps an entity reference between text"
    " nodes, its content the replacement text")
  xmlFree(content);
  xmlFreeDoc(doc);
#endif
  END_SET("libxml2 trees as GSXMLTree uses them")
  return 0;
}
