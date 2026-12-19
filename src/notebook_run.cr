require "./lifecycle_symbols"
require "./lifecycle_fixture"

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
  @draft = LifecycleFixture.load("open")
  @published = LifecycleFixture.load("changed")
  @appendix = LifecycleFixture.load("inserted")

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

    persist(@draft.text)
    notebook = {uri: @book, notebookType: TYPE, version: 1, cells: [cell(@cell)]}
    @client.notify(OPEN, {notebookDocument: notebook, cellTextDocuments: [document(@cell, @draft.text)]})
    @results[OPEN] = @symbols.cell(@cell, @draft.symbol)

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

  private def persist(text)
    metadata = {language_info: {name: "crystal"}}
    code = {cell_type: "code", execution_count: nil, metadata: {} of String => String,
            outputs: [] of String, source: text}
    File.write(@path, {nbformat: 4, nbformat_minor: 4, metadata: metadata, cells: [code]}.to_json)
  end

  private def change_text
    content = {document: {uri: @cell, version: 2}, changes: [{text: @published.text}]}
    @client.notify(EDIT, {notebookDocument: {uri: @book, version: 2}, change: {cells: {textContent: [content]}}})
    @results[EDIT] = @symbols.cell(@cell, @published.symbol, @draft.symbol)
  end

  private def change_structure
    insert = {array:   {start: 1, deleteCount: 0, cells: [cell(@extra)]},
              didOpen: [document(@extra, @appendix.text)]}
    @client.notify(EDIT, {notebookDocument: {uri: @book, version: 3}, change: {cells: {structure: insert}}})
    @results[INSERT] = @symbols.cell(@extra, @appendix.symbol)
    indexed = @symbols.indexed?(@appendix.symbol, @extra)

    unless enabled?
      return
    end

    remove = {array: {start: 1, deleteCount: 1}, didClose: [{uri: @extra}]}
    @client.notify(EDIT, {notebookDocument: {uri: @book, version: 4}, change: {cells: {structure: remove}}})
    @results[REMOVE] = indexed ? @symbols.workspace(@appendix.symbol, nil, @extra) : "unobserved"
  end

  private def save_and_close
    if @registry.notebook?(@path, TYPE, save: true)
      persist(@published.text)
      @client.notify(SAVE, {notebookDocument: {uri: @book}})
      @results[SAVE] = @symbols.cell(@cell, @published.symbol, @draft.symbol)
    end

    indexed = @symbols.indexed?(@published.symbol, @cell)
    if enabled?
      @client.notify(CLOSE, {notebookDocument: {uri: @book}, cellTextDocuments: [{uri: @cell}]})
      @results[CLOSE] = indexed ? @symbols.workspace(@published.symbol, nil, @cell) : "unobserved"
    end
  end
end
