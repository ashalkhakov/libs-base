#import "Testing.h"
#import "GNUstepBase/GSConfig.h"
#if GS_USE_LIBXML
#include <string.h>
#include <libxml/tree.h>
#include <libxml/parser.h>
#define	X(s)	((const xmlChar *)(s))
#endif

int main()
{
  START_SET("libxml2 namespaces as GSXMLTree uses them")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  const char	*s = "<r xmlns:p='urn:p'><p:c/></r>";
  xmlDocPtr	doc;
  xmlDocPtr	src;
  xmlNodePtr	root;
  xmlNodePtr	child;
  xmlNodePtr	copy;
  xmlNodePtr	e;
  xmlAttrPtr	a;
  xmlNsPtr	ns;
  xmlNsPtr	found;

  doc = xmlNewDoc(X("1.0"));
  root = xmlNewDocNode(doc, NULL, X("r"), NULL);
  xmlDocSetRootElement(doc, root);
  child = xmlNewChild(root, NULL, X("c"), NULL);
  ns = xmlNewNs(NULL, X("urn:p"), X("p"));
  root->ns = ns;
  PASS(xmlSearchNs(doc, child, X("p")) == ns,
    "GSXMLScopeNs: xmlSearchNs() gives an ancestor's namespace that nothing"
    " declares")
  PASS(xmlSearchNs(doc, root, X("p")) == NULL,
    "and not the node's own")
  root->ns = NULL;
  xmlFreeNs(ns);

  PASS(doc->oldNs == NULL, "a new document has no oldNs")
  found = xmlSearchNs(doc, child, X("xml"));
  PASS(found != NULL && found == doc->oldNs
    && xmlStrEqual(found->href, XML_XML_NAMESPACE)
    && xmlStrEqual(found->prefix, X("xml")),
    "ensure_oldNs: xmlSearchNs() gives the xml namespace as the first of the"
    " document's oldNs")
  ns = xmlNewNs(NULL, X("urn:q"), X("q"));
  doc->oldNs->next = ns;
  PASS(xmlSearchNs(doc, child, X("xml")) == doc->oldNs
    && doc->oldNs->next == ns,
    "ensure_oldNs: xmlSearchNs() keeps the namespaces after the xml one")
  PASS(xmlSearchNs(doc, child, X("q")) == NULL,
    "GSXMLPlaceholderNs: xmlSearchNs() does not give a namespace in oldNs")
  xmlFreeDoc(doc);

  ns = xmlNewNs(NULL, X("urn:p"), X("p"));
  PASS(ns != NULL && ns->next == NULL && ns->type == XML_LOCAL_NAMESPACE
    && xmlStrEqual(ns->href, X("urn:p")) && xmlStrEqual(ns->prefix, X("p")),
    "GSXMLPlaceholderNs: xmlNewNs() without a node makes a namespace linked"
    " nowhere")
  xmlFreeNs(ns);

  doc = xmlReadMemory(s, (int)strlen(s), NULL, NULL, 0);
  child = xmlDocGetRootElement(doc)->children;
  copy = xmlCopyNode(child, 1);
  PASS(copy->nsDef != NULL && copy->ns == copy->nsDef
    && xmlStrEqual(copy->nsDef->prefix, X("p"))
    && xmlStrEqual(copy->nsDef->href, X("urn:p")),
    "GSXMLCopyTree: xmlCopyNode() declares on the copy a namespace declared"
    " above the original")
  xmlFreeNode(copy);
  xmlFreeDoc(doc);

  e = xmlNewNode(NULL, X("e"));
  ns = xmlNewNs(NULL, X("urn:d"), NULL);
  e->ns = ns;
  copy = xmlCopyNode(e, 1);
  PASS(copy->ns != ns && copy->nsDef != NULL && copy->ns == copy->nsDef
    && xmlStrEqual(copy->nsDef->href, X("urn:d"))
    && xmlStrEqual(copy->nsDef->prefix, X("default")),
    "GSXMLCopyTree: xmlCopyNode() declares a default namespace declared"
    " nowhere under the prefix default")
  xmlFreeNode(copy);

  src = xmlNewDoc(X("1.0"));
  xmlSetTreeDoc(e, src);
  doc = xmlNewDoc(X("1.0"));
  root = xmlNewDocNode(doc, NULL, X("r"), NULL);
  xmlDocSetRootElement(doc, root);
  PASS(xmlDOMWrapAdoptNode(NULL, src, e, doc, root, 0) == 0
    && e->ns != ns && e->ns != NULL && xmlStrEqual(e->ns->href, X("urn:d")),
    "GSXMLInsertChild: xmlDOMWrapAdoptNode() binds a node whose namespace is"
    " declared nowhere to a declaration of its own")
  e->ns = NULL;
  xmlFreeNode(e);
  xmlFreeNs(ns);
  xmlFreeDoc(src);

  found = xmlNewNs(root, X("urn:x"), X("q"));
  src = xmlNewDoc(X("1.0"));
  a = xmlNewDocProp(src, X("a"), X("v"));
  ns = xmlNewNs(NULL, X("urn:x"), X("p"));
  a->ns = ns;
  PASS(xmlDOMWrapAdoptNode(NULL, src, (xmlNodePtr)a, doc, root, 0) == 0
    && a->ns == found,
    "GSXMLAddAttribute: xmlDOMWrapAdoptNode() binds an attribute to the"
    " declaration in scope with its URI, whatever its prefix")
  xmlFreeProp(a);
  xmlFreeNs(ns);
  xmlFreeDoc(src);
  xmlFreeDoc(doc);
#endif
  END_SET("libxml2 namespaces as GSXMLTree uses them")
  return 0;
}
