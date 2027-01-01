// The words of a chart are drawn as they are written. Two things Mermaid does to
// them are answered here, each at the one request it makes of the browser.
(words) => {
  // 1. It turns a label at its spaces, then cuts a word wider than the box
  // between two letters. It asks for those letters with a segmenter made without
  // arguments, and walks the whole answer. That one request is answered with the
  // word itself, so the box grows to hold it. Every other segmenter, and any text
  // in a script written without spaces, keeps the browser's own answer.
  const mayCut = new RegExp(words.cut, "u"), turns = new RegExp(words.turns);
  Intl.Segmenter = new Proxy(Intl.Segmenter, {
    construct(Segmenter, args, target) {
      const segmenter = Reflect.construct(Segmenter, args, target);
      if (args.length) return segmenter;
      return Object.defineProperty(segmenter, "segment", { value: (input) => {
        const text = String(input);
        const letters = Segmenter.prototype.segment.call(segmenter, text);
        if (!text || mayCut.test(text)) return letters;
        return Object.defineProperty(letters, Symbol.iterator, { value: function* () {
          let index = 0;
          for (const segment of text.split(turns)) {
            yield { segment, index, input: text };
            index += segment.length;
          }
        } });
      } });
    },
  });

  // 2. It has each label read as HTML, to clean it, and the name in Option<Node>
  // is then lost as a tag nobody knows. While a chart is being drawn, a bracket
  // that opens no tag of the kind charts use is read as a bracket. This only ever
  // turns markup into text, and a whole drawing is left as it is. Some kinds of
  // chart write the bracket's HTML name instead: Claude reads the finished
  // drawing once more before it cleans and shows it, and there it is put right.
  const tag = new RegExp(words.tags), drawing = new RegExp(words.drawing), finished = new RegExp(words.finished);
  const mend = (html) => {
    if (!globalThis[words.whileDrawing]) return finished.test(html) ? html.replace(/&amp;(?=[lg]t;)/g, "&") : html;
    return drawing.test(html) ? html :
      html.replace(/<(?=\/?([A-Za-z][^\s<>/]*))/g, (bracket, name) => tag.test(name) ? bracket : "&lt;");
  };
  const parse = DOMParser.prototype.parseFromString;
  DOMParser.prototype.parseFromString = function (input, type) {
    if (type === "text/html") {
      // The page may hand over a trusted object. Nothing changed: it is passed on
      // as it came. A page that came to refuse a plain text gets its own reading.
      const html = String(input), mended = mend(html);
      if (mended !== html) try { return parse.call(this, mended, type); } catch { /* as it came */ }
    }
    return parse.call(this, input, type);
  };
}
