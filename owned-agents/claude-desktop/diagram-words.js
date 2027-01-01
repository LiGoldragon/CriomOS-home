// Mermaid turns a label at its spaces, then cuts a word wider than the box
// between two letters. It asks for those letters with a segmenter made without
// arguments, and walks the whole answer. That one request is answered with the
// word itself, so the box grows to hold it. Every other segmenter, and any text
// in a script written without spaces, keeps the browser's own answer.
(cutWords) => {
  const mayCut = new RegExp(cutWords, "u");
  Intl.Segmenter = new Proxy(Intl.Segmenter, {
    construct(Segmenter, args, target) {
      const segmenter = Reflect.construct(Segmenter, args, target);
      if (args.length) return segmenter;
      return Object.defineProperty(segmenter, "segment", { value: (input) => {
        const text = String(input);
        const letters = Segmenter.prototype.segment.call(segmenter, text);
        if (!text || mayCut.test(text)) return letters;
        return Object.defineProperty(letters, Symbol.iterator, {
          value: () => [{ segment: text, index: 0, input: text }].values(),
        });
      } });
    },
  });
}
