// io/XmlText.h on Apple's platforms: libxml2's reader (in the SDK) builds the tree; the writer is a few lines of our
// own, writing what XmlLite writes on Windows (the declaration upstream writes, "<x />" for empty elements, LF line
// ends), so a notebook saved on either platform has the same bytes and a git diff shows only real changes.
//
// The reader keeps everything the tree keeps: text, whitespace, CDATA, comments, processing instructions, attributes in
// their order. DTDs are refused (Xournal++ never writes one; entities could expand without bound), nothing is loaded
// from the network.
#include "xournal/io/XmlText.h"

#include "xournal/base/Error.h"
#include "xournal/base/Text.h"

#include <libxml/xmlreader.h>

#include <format>
#include <memory>
#include <string>
#include <vector>

namespace xournal::io
{
    namespace
    {
        struct ReaderDeleter
        {
            void operator()(xmlTextReaderPtr r) const { xmlFreeTextReader(r); }
        };

        std::wstring W(xmlChar const* s) { return s ? FromUtf8(reinterpret_cast<char const*>(s)) : std::wstring(); }

        // libxml2 returns copies for these; the caller frees them.
        std::wstring Take(xmlChar* s)
        {
            std::wstring w = W(s);
            xmlFree(s);
            return w;
        }

        void ReadAttributes(xmlTextReaderPtr reader, XmlElement& element)
        {
            int more = xmlTextReaderMoveToFirstAttribute(reader);
            while (more == 1)
            {
                if (!xmlTextReaderIsDefault(reader))
                {
                    element.AddAttribute({ W(xmlTextReaderConstName(reader)), Take(xmlTextReaderValue(reader)),
                        W(xmlTextReaderConstNamespaceUri(reader)) });
                }
                more = xmlTextReaderMoveToNextAttribute(reader);
            }
            if (more < 0)
            {
                ThrowInvalidData("XML: reading an attribute failed");
            }
            xmlTextReaderMoveToElement(reader);
        }

        // libxml2 reports errors through a callback; the first one names the place.
        struct ParseError
        {
            std::string message;
        };

        void OnError(void* arg, char const* msg, xmlParserSeverities severity, xmlTextReaderLocatorPtr locator)
        {
            auto* error = static_cast<ParseError*>(arg);
            if (severity == XML_PARSER_SEVERITY_ERROR && error->message.empty())
            {
                std::string text = msg ? msg : "";
                while (!text.empty() && (text.back() == '\n' || text.back() == ' '))
                {
                    text.pop_back();
                }
                error->message = std::format("XML at line {}: {}", xmlTextReaderLocatorLineNumber(locator), text);
            }
        }

        // --- writing ---

        void Escape(std::string& out, std::wstring_view text, bool attribute)
        {
            std::string utf8 = ToUtf8(text);
            for (char c : utf8)
            {
                switch (c)
                {
                case '&': out += "&amp;"; break;
                case '<': out += "&lt;"; break;
                case '>': out += "&gt;"; break;
                case '"':
                    if (attribute) out += "&quot;";
                    else out += c;
                    break;
                case '\t':
                    if (attribute) out += "&#x9;";
                    else out += c;
                    break;
                case '\n':
                    if (attribute) out += "&#xA;";
                    else out += c; // the tree's line breaks are LF; written as LF (upstream's files have LF)
                    break;
                case '\r': out += "&#xD;"; break;
                default: out += c;
                }
            }
        }

        void WriteElement(std::string& out, XmlElement const& element)
        {
            out += '<';
            out += ToUtf8(element.Name());
            for (auto const& a : element.Attributes())
            {
                out += ' ';
                out += ToUtf8(a.name);
                out += "=\"";
                Escape(out, a.value, true);
                out += '"';
            }
            if (element.Nodes().empty())
            {
                out += " />"; // as XmlLite and upstream write an empty element
                return;
            }
            out += '>';
            for (auto const& node : element.Nodes())
            {
                switch (node.kind)
                {
                case XmlNodeKind::Element: WriteElement(out, *node.element); break;
                case XmlNodeKind::Text:
                case XmlNodeKind::Whitespace: Escape(out, node.text, false); break;
                case XmlNodeKind::CData:
                {
                    // "]]>" cannot be inside a section: it is split across two
                    std::string text = ToUtf8(node.text);
                    size_t at;
                    while ((at = text.find("]]>")) != std::string::npos)
                    {
                        out += "<![CDATA[" + text.substr(0, at + 2) + "]]>";
                        text.erase(0, at + 2);
                    }
                    out += "<![CDATA[" + text + "]]>";
                    break;
                }
                case XmlNodeKind::Comment: out += "<!--" + ToUtf8(node.text) + "-->"; break;
                case XmlNodeKind::ProcessingInstruction:
                    out += "<?" + ToUtf8(node.target);
                    if (!node.text.empty())
                    {
                        out += ' ' + ToUtf8(node.text);
                    }
                    out += "?>";
                    break;
                }
            }
            out += "</" + ToUtf8(element.Name()) + '>';
        }
    }

    XmlElementPtr ParseXml(std::span<std::uint8_t const> text)
    {
        // XML_PARSE_HUGE: a picture or embedded PDF can be a text node of more than libxml2's default 10 MB limit; the
        // limits it lifts are about entity expansion, which a document without a DTD cannot use.
        int options = XML_PARSE_NONET | XML_PARSE_HUGE | XML_PARSE_NOWARNING;
        std::unique_ptr<xmlTextReader, ReaderDeleter> reader(xmlReaderForMemory(reinterpret_cast<char const*>(text.data()),
            static_cast<int>(text.size()), nullptr, nullptr, options));
        if (!reader)
        {
            ThrowInvalidData("XML: could not start the reader");
        }
        ParseError error;
        xmlTextReaderSetErrorHandler(reader.get(), OnError, &error);

        XmlElementPtr root;
        std::vector<XmlElement*> open; // the elements being read, innermost last
        int status;
        while ((status = xmlTextReaderRead(reader.get())) == 1)
        {
            int type = xmlTextReaderNodeType(reader.get());
            switch (type)
            {
            case XML_READER_TYPE_ELEMENT:
            {
                bool empty = xmlTextReaderIsEmptyElement(reader.get()) == 1;
                auto element = std::make_shared<XmlElement>(W(xmlTextReaderConstName(reader.get())),
                    W(xmlTextReaderConstNamespaceUri(reader.get())));
                ReadAttributes(reader.get(), *element);
                XmlElement* raw = element.get();
                if (open.empty())
                {
                    root = std::move(element);
                }
                else
                {
                    open.back()->Append(std::move(element));
                }
                if (!empty)
                {
                    open.push_back(raw);
                }
                break;
            }
            case XML_READER_TYPE_END_ELEMENT:
                if (!open.empty())
                {
                    open.pop_back();
                }
                break;
            case XML_READER_TYPE_DOCUMENT_TYPE:
                ThrowInvalidData("XML with a document type (DTD) is refused");
            case XML_READER_TYPE_TEXT:
            case XML_READER_TYPE_WHITESPACE:
            case XML_READER_TYPE_SIGNIFICANT_WHITESPACE:
            case XML_READER_TYPE_CDATA:
            case XML_READER_TYPE_COMMENT:
            case XML_READER_TYPE_PROCESSING_INSTRUCTION:
            {
                if (open.empty())
                {
                    break; // outside the document element (prolog, epilog): not part of the document
                }
                XmlNodeKind kind = type == XML_READER_TYPE_TEXT ? XmlNodeKind::Text
                    : type == XML_READER_TYPE_CDATA ? XmlNodeKind::CData
                    : type == XML_READER_TYPE_COMMENT ? XmlNodeKind::Comment
                    : type == XML_READER_TYPE_PROCESSING_INSTRUCTION ? XmlNodeKind::ProcessingInstruction
                    : XmlNodeKind::Whitespace;
                XmlNode node{ kind, nullptr, W(xmlTextReaderConstValue(reader.get())), {} };
                if (kind == XmlNodeKind::ProcessingInstruction)
                {
                    node.target = W(xmlTextReaderConstName(reader.get()));
                }
                open.back()->AppendNode(std::move(node));
                break;
            }
            default:
                break; // entity references cannot occur (no DTD), the declaration is not a node
            }
        }
        if (status < 0 || !error.message.empty())
        {
            ThrowInvalidData(error.message.empty() ? std::string("XML is malformed") : error.message);
        }
        if (!root)
        {
            ThrowInvalidData("XML without a document element");
        }
        return root;
    }

    std::vector<std::uint8_t> SerializeXml(XmlElement const& root)
    {
        std::string out = "<?xml version=\"1.0\" encoding=\"utf-8\" standalone=\"no\"?>";
        WriteElement(out, root);
        return { out.begin(), out.end() };
    }
}
