require "./lifecycle_symbols"

class NotebookRun
  TYPE   = "jupyter-notebook"
  OPEN   = "notebookDocument/didOpen"
  EDIT   = "notebookDocument/didChange"
  SAVE   = "notebookDocument/didSave"
  CLOSE  = "notebookDocument/didClose"
  INSERT = "#{EDIT} (insert)"
  REMOVE = "#{EDIT} (remove)"

  @path : String
  @book : String
  @cell : String
  @extra : String
  @draft = File.read("protocol/lifecycle/open.cr")
  @published = File.read("protocol/lifecycle/changed.cr")
  @appendix = File.read("protocol/lifecycle/inserted.cr")

  def initialize(@client : Client, @registry : Registrations, @symbols : LifecycleSymbols,
                 root : String, @results : Hash(String, String)) : Nil
    @path = File.join(root, "example.ipynb")
    @book = Client.file_uri(@path)
    @cell = Client.file_uri(File.join(root, "cell-1.cr"))
    @extra = Client.file_uri(File.join(root, "cell-2.cr"))
  end

  def exercise : Nil
    [OPEN, EDIT, INSERT, REMOVE, SAVE, CLOSE].each { |key| @results[key] = "unsupported" }
    unless enabled?
      return
    end

    persist(@draft)
    notebook = {uri: @book, notebookType: TYPE, version: 1, cells: [cell(@cell)]}
    @client.notify(OPEN, {notebookDocument: notebook, cellTextDocuments: [document(@cell, @draft)]})
    @results[OPEN] = @symbols.cell(@cell, name(@draft))

    if enabled?
      change_text
    end
    if enabled?
      change_structure
    end
    if enabled?
      save_and_close
    end
  end

  private def enabled?
    @registry.notebook?(@path, TYPE)
  end

  private def cell(uri)
    {kind: 2, document: uri}
  end

  private def document(uri, text)
    {uri: uri, languageId: "crystal", version: 1, text: text}
  end

  private def name(text)
    text.lines.first.lchop("class ")
  end

  private def persist(text)
    metadata = {language_info: {name: "crystal"}}
    code = {cell_type: "code", execution_count: nil, metadata: {} of String => String,
            outputs: [] of String, source: text}
    File.write(@path, {nbformat: 4, nbformat_minor: 4, metadata: metadata, cells: [code]}.to_json)
  end

  private def change_text
    content = {document: {uri: @cell, version: 2}, changes: [{text: @published}]}
    @client.notify(EDIT, {notebookDocument: {uri: @book, version: 2}, change: {cells: {textContent: [content]}}})
    @results[EDIT] = @symbols.cell(@cell, name(@published), name(@draft))
  end

  private def change_structure
    insert = {array:   {start: 1, deleteCount: 0, cells: [cell(@extra)]},
              didOpen: [document(@extra, @appendix)]}
    @client.notify(EDIT, {notebookDocument: {uri: @book, version: 3}, change: {cells: {structure: insert}}})
    @results[INSERT] = @symbols.cell(@extra, name(@appendix))
    indexed = @symbols.indexed?(name(@appendix), @extra)

    unless enabled?
      return
    end

    remove = {array: {start: 1, deleteCount: 1}, didClose: [{uri: @extra}]}
    @client.notify(EDIT, {notebookDocument: {uri: @book, version: 4}, change: {cells: {structure: remove}}})
    @results[REMOVE] = indexed ? @symbols.workspace(name(@appendix), nil, @extra) : "unobserved"
  end

  private def save_and_close
    if @registry.notebook?(@path, TYPE, save: true)
      persist(@published)
      @client.notify(SAVE, {notebookDocument: {uri: @book}})
      @results[SAVE] = @symbols.cell(@cell, name(@published), name(@draft))
    end

    indexed = @symbols.indexed?(name(@published), @cell)
    if enabled?
      @client.notify(CLOSE, {notebookDocument: {uri: @book}, cellTextDocuments: [{uri: @cell}]})
      @results[CLOSE] = indexed ? @symbols.workspace(name(@published), nil, @cell) : "unobserved"
    end
  end
end
