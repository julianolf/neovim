---@type {header:string,[integer]:[string,string]}[]
local options_list = {
  {
    header = 'important',
    { 'cpoptions', 'list of flags to specify Vi compatibility' },
    { 'runtimepath', 'list of directories used for runtime files and plugins' },
    { 'packpath', 'list of directories used for plugin packages' },
    { 'helpfile', 'name of the main help file' },
  },
  {
    header = 'moving around, searching and patterns',
    { 'whichwrap', 'list of flags specifying which commands wrap to another line' },
    {
      'startofline',
      'many jump commands move the cursor to the first non-blank\ncharacter of a line',
    },
    { 'follow', 'multicursor: motions cascade to all cursors' },
    { 'paragraphs', 'nroff macro names that separate paragraphs' },
    { 'sections', 'nroff macro names that separate sections' },
    { 'path', 'list of directory names used for file searching' },
    { 'findfunc', 'function called for :find' },
    { 'cdhome', ':cd without argument goes to the home directory' },
    { 'cdpath', 'list of directory names used for :cd' },
    { 'autochdir', 'change to directory of file in buffer' },
    { 'wrapscan', 'search commands wrap around the end of the buffer' },
    { 'incsearch', 'show match for partly typed search command' },
    { 'regexpengine', 'select the default regexp engine used' },
    { 'ignorecase', 'ignore case when using a search pattern' },
    { 'smartcase', "override 'ignorecase' when pattern has upper case characters" },
    { 'maxsearchcount', 'maximum number for the search count feature' },
    { 'casemap', 'what method to use for changing case of letters' },
    { 'maxmempattern', 'maximum amount of memory in Kbyte used for pattern matching' },
    { 'define', 'pattern for a macro definition line' },
    { 'include', 'pattern for an include-file line' },
    { 'includeexpr', 'expression used to transform an include line to a file name' },
    { 'jumpoptions', 'controls the behavior of the jumplist' },
  },
  {
    header = 'tags',
    { 'tagbsearch', 'use binary searching in tags files' },
    { 'taglength', 'number of significant characters in a tag name or zero' },
    { 'tags', 'list of file names to search for tags' },
    {
      'tagcase',
      'how to handle case when searching in tags files:\n"followic" to follow \'ignorecase\', "ignore" or "match"',
    },
    { 'tagrelative', 'file names in a tags file are relative to the tags file' },
    { 'tagstack', 'a :tag command will use the tagstack' },
    { 'showfulltag', 'when completing tags in Insert mode show more info' },
    { 'tagfunc', 'a function to be used to perform tag searches' },
  },
  {
    header = 'displaying text',
    { 'scroll', 'number of lines to scroll for CTRL-U and CTRL-D' },
    { 'smoothscroll', 'scroll by screen line' },
    { 'scrolloff', 'number of screen lines to show around the cursor' },
    { 'scrolloffpad', 'vertically center cursor even at end of file' },
    { 'wrap', 'long lines wrap' },
    { 'linebreak', "wrap long lines at a character in 'breakat'" },
    { 'breakindent', 'preserve indentation in wrapped text' },
    { 'breakindentopt', 'adjust breakindent behaviour' },
    { 'breakat', 'which characters might cause a line break' },
    { 'showbreak', 'string to put before wrapped screen lines' },
    { 'sidescroll', 'minimal number of columns to scroll horizontally' },
    { 'sidescrolloff', 'minimal number of columns to keep left and right of the cursor' },
    {
      'display',
      'include "lastline" to show the last line even if it doesn\'t fit\ninclude "uhex" to show unprintable characters as a hex number',
    },
    {
      'fillchars',
      'characters to use for the status line, folds, diffs,\nbuffer text, filler lines and truncation in the completion menu',
    },
    { 'cmdheight', 'number of lines used for the command-line' },
    { 'columns', 'width of the display' },
    { 'lines', 'number of lines in the display' },
    { 'window', 'number of lines to scroll for CTRL-F and CTRL-B' },
    { 'lazyredraw', "don't redraw while executing macros" },
    { 'redrawtime', "timeout for 'hlsearch' and :match highlighting in msec" },
    { 'writedelay', 'delay in msec for each char written to the display' },
    { 'redrawdebug', 'change the way redrawing works (debug)' },
    { 'list', 'show <Tab> as ^I and end-of-line as $' },
    { 'listchars', 'list of strings used for list mode' },
    { 'number', 'show the line number for each line' },
    { 'relativenumber', 'show the relative line number for each line' },
    { 'numberwidth', 'number of columns to use for the line number' },
    { 'chistory', 'maximum number of quickfix lists that can be stored in history' },
    { 'lhistory', 'maximum number of location lists that can be stored in history' },
    { 'conceallevel', 'controls whether concealable text is hidden' },
    { 'concealcursor', 'modes in which text in the cursor line can be concealed' },
  },
  {
    header = 'syntax, highlighting and spelling',
    { 'background', '"dark" or "light"; the background color brightness' },
    { 'filetype', 'type of file; triggers the FileType event when set' },
    { 'syntax', 'name of syntax highlighting used' },
    { 'synmaxcol', 'maximum column to look for syntax items' },
    { 'hlsearch', 'highlight all matches for the last used search pattern' },
    { 'termguicolors', 'use GUI colors for the terminal' },
    { 'cursorcolumn', 'highlight the screen column of the cursor' },
    { 'cursorline', 'highlight the screen line of the cursor' },
    { 'cursorlineopt', "specifies which area 'cursorline' highlights" },
    { 'colorcolumn', 'columns to highlight' },
    { 'spell', 'highlight spelling mistakes' },
    { 'spelllang', 'list of accepted languages' },
    { 'spellfile', 'file that "zg" adds good words to' },
    { 'spellcapcheck', 'pattern to locate the end of a sentence' },
    { 'spelloptions', 'flags to change how spell checking works' },
    { 'spellsuggest', 'methods used to suggest corrections' },
    { 'mkspellmem', 'amount of memory used by :mkspell before compressing' },
    { 'winhighlight', 'override highlighting-groups window-locally' },
  },
  {
    header = 'multiple windows',
    { 'laststatus', '0, 1, 2 or 3; when to use a status line for the last window' },
    { 'statuscolumn', 'custom format for the status column' },
    { 'statusline', 'alternate format to be used for a status line' },
    { 'equalalways', 'make all windows the same size when adding/removing windows' },
    { 'eadirection', 'in which direction \'equalalways\' works: "ver", "hor" or "both"' },
    { 'winheight', 'minimal number of lines used for the current window' },
    { 'winminheight', 'minimal number of lines used for any window' },
    { 'winfixbuf', 'keep window focused on a single buffer' },
    { 'winfixheight', 'keep the height of the window' },
    { 'winfixwidth', 'keep the width of the window' },
    { 'winwidth', 'minimal number of columns used for the current window' },
    { 'winminwidth', 'minimal number of columns used for any window' },
    { 'winpinned', 'prevent closing window with :only and :fclose' },
    { 'helpheight', 'initial height of the help window' },
    { 'previewheight', 'default height for the preview window' },
    { 'previewpopup', 'use floating window for preview' },
    { 'previewwindow', 'identifies the preview window' },
    { 'winbar', 'custom format for the window bar' },
    { 'winborder', 'border of floating window' },
    { 'winblend', 'transparency level for floating windows' },
    { 'hidden', "don't unload a buffer when no longer shown in a window" },
    { 'switchbuf', '"useopen" and/or "split"; which window to use when jumping\nto a buffer' },
    { 'splitbelow', 'a new window is put below the current one' },
    { 'splitkeep', 'determines scroll behavior for split windows' },
    { 'splitright', 'a new window is put right of the current one' },
    { 'scrollbind', 'this window scrolls together with other bound windows' },
    { 'scrollopt', '"ver", "hor" and/or "jump"; list of options for \'scrollbind\'' },
    { 'cursorbind', "this window's cursor moves together with other bound windows" },
  },
  {
    header = 'multiple tab pages',
    { 'showtabline', '0, 1 or 2; when to use a tab pages line' },
    { 'tabclose', 'behaviour when closing tab pages: left, uselast or empty' },
    { 'tabpagemax', 'maximum number of tab pages to open for -p and "tab all"' },
    { 'tabline', 'custom tab pages line' },
  },
  {
    header = 'terminal',
    { 'scrolljump', 'minimal number of lines to scroll at a time' },
    { 'guicursor', 'specifies what the cursor looks like in different modes' },
    { 'title', 'show info in the window title' },
    { 'titlelen', "percentage of 'columns' used for the window title" },
    { 'titlestring', 'when not empty, string to be used for the window title' },
    { 'titleold', 'string to restore the title to when exiting Vim' },
    { 'icon', 'set the text of the icon for this window' },
    { 'iconstring', 'when not empty, text for the icon of this window' },
  },
  {
    header = 'using the mouse',
    { 'mouse', 'list of flags for using the mouse' },
    { 'mousescroll', 'amount to scroll by when scrolling with a mouse' },
    { 'mousefocus', 'the window with the mouse pointer becomes the current one' },
    { 'mousehide', 'hide the mouse pointer while typing' },
    {
      'mousemodel',
      '"extend", "popup" or "popup_setpos"; what the right\nmouse button is used for',
    },
    { 'mousetime', 'maximum time in msec to recognize a double-click' },
    { 'mousemoveevent', 'deliver mouse move events to input queue' },
  },
  {
    header = 'GUI',
    { 'guifont', 'list of font names to be used in the GUI' },
    { 'guifontwide', 'list of font names to be used for double-wide characters' },
    { 'browsedir', '"last", "buffer" or "current": which directory used for\nthe file browser' },
    { 'langmenu', 'language to be used for the menus' },
    { 'menuitems', 'maximum number of items in one menu' },
    { 'winaltkeys', '"no", "yes" or "menu"; how to use the ALT key' },
    { 'linespace', 'number of pixel lines to use between characters' },
    { 'termsync', 'synchronize redraw output with the host terminal' },
  },
  {
    header = 'messages and info',
    { 'shortmess', 'list of flags to make messages shorter' },
    { 'messagesopt', 'options for outputting messages' },
    { 'showcmd', "show (partial) command keys in location given by 'showcmdloc'" },
    { 'showcmdloc', "location where to show the (partial) command keys for 'showcmd'" },
    { 'showmode', 'display the current mode in the status line' },
    { 'ruler', 'show cursor position below each window' },
    { 'rulerformat', 'alternate format to be used for the ruler' },
    { 'report', 'threshold for reporting number of changed lines' },
    { 'verbose', 'the higher the more messages are given' },
    { 'verbosefile', 'file to write messages in' },
    { 'more', 'pause listings when the screen is full' },
    { 'confirm', 'start a dialog when a command fails' },
    { 'errorbells', 'ring the bell for error messages' },
    { 'visualbell', 'use a visual bell instead of beeping' },
    { 'belloff', 'do not ring the bell for these reasons' },
    { 'helplang', 'list of preferred languages for finding help' },
  },
  {
    header = 'selecting text',
    { 'selection', '"old", "inclusive" or "exclusive"; how selecting text behaves' },
    {
      'selectmode',
      '"mouse", "key" and/or "cmd"; when to start Select mode\ninstead of Visual mode',
    },
    {
      'clipboard',
      '"unnamed" to use the * register like unnamed register\n"autoselect" to always put selected text on the clipboard',
    },
    { 'keymodel', '"startsel" and/or "stopsel"; what special keys can do' },
  },
  {
    header = 'editing text',
    { 'undolevels', 'maximum number of changes that can be undone' },
    { 'undofile', 'automatically save and restore undo history' },
    { 'undodir', 'list of directories for undo files' },
    { 'undoreload', 'maximum number lines to save for undo on a buffer reload' },
    { 'modified', 'changes have been made and not written to a file' },
    { 'readonly', 'buffer is not to be written' },
    { 'modifiable', 'changes to the text are possible' },
    { 'textwidth', 'line length above which to break a line' },
    { 'wrapmargin', 'margin from the right in which to break a line' },
    { 'backspace', 'specifies what <BS>, CTRL-W, etc. can do in Insert mode' },
    { 'comments', 'definition of what comment lines look like' },
    { 'commentstring', 'template for comments; used to put the marker in' },
    { 'formatoptions', 'list of flags that tell how automatic formatting works' },
    { 'formatlistpat', 'pattern to recognize a numbered list' },
    { 'formatexpr', 'expression used for "gq" to format lines' },
    { 'complete', 'specifies how Insert mode completion works for CTRL-N and CTRL-P' },
    { 'autocomplete', 'automatic completion in insert mode' },
    { 'autocompletetimeout', "initial decay timeout for 'autocomplete' algorithm" },
    { 'completetimeout', 'initial decay timeout for CTRL-N and CTRL-P completion' },
    { 'autocompletedelay', 'delay in msec before menu appears after typing' },
    { 'completeopt', 'whether to use a popup menu for Insert mode completion' },
    { 'completeitemalign', 'popup menu item align order' },
    { 'pumheight', 'maximum height of the popup menu' },
    { 'pumwidth', 'minimum width of the popup menu' },
    { 'pummaxwidth', 'maximum width of the popup menu' },
    { 'pumblend', 'transparency level of popup menu' },
    { 'pumborder', 'border of popupmenu' },
    { 'completefunc', 'user defined function for Insert mode completion' },
    { 'omnifunc', 'function for filetype-specific Insert mode completion' },
    { 'dictionary', 'list of dictionary files for keyword completion' },
    { 'thesaurus', 'list of thesaurus files for keyword completion' },
    { 'thesaurusfunc', 'function used for thesaurus completion' },
    { 'infercase', 'adjust case of a keyword completion match' },
    { 'digraph', 'enable entering digraphs with c1 <BS> c2' },
    { 'tildeop', 'the "~" command behaves like an operator' },
    { 'operatorfunc', 'function called for the "g@" operator' },
    { 'showmatch', 'when inserting a bracket, briefly jump to its match' },
    { 'matchtime', "tenth of a second to show a match for 'showmatch'" },
    { 'matchpairs', 'list of pairs that match for the "%" command' },
    { 'joinspaces', "use two spaces after '.' when joining a line" },
    {
      'nrformats',
      '"alpha", "octal", "hex", "bin" and/or "unsigned"; number formats\nrecognized for CTRL-A and CTRL-X commands',
    },
  },
  {
    header = 'tabs and indenting',
    { 'tabstop', 'number of spaces a <Tab> in the text stands for' },
    { 'shiftwidth', 'number of spaces used for each step of (auto)indent' },
    { 'vartabstop', 'list of number of spaces a tab counts for' },
    { 'varsofttabstop', 'list of number of spaces a soft tabsstop counts for' },
    { 'smarttab', "a <Tab> in an indent inserts 'shiftwidth' spaces" },
    { 'softtabstop', 'if non-zero, number of spaces to insert for a <Tab>' },
    { 'shiftround', 'round to \'shiftwidth\' for "<<" and ">>"' },
    { 'expandtab', 'expand <Tab> to spaces in Insert mode' },
    { 'autoindent', 'automatically set the indent of a new line' },
    { 'smartindent', 'do clever autoindenting' },
    { 'cindent', 'enable specific indenting for C code' },
    { 'cinoptions', 'options for C-indenting' },
    { 'cinkeys', 'keys that trigger C-indenting in Insert mode' },
    { 'cinwords', 'list of words that cause more C-indent' },
    { 'cinscopedecls', 'list of scope declaration names used by cino-g' },
    { 'indentexpr', 'expression used to obtain the indent of a line' },
    { 'indentkeys', "keys that trigger indenting with 'indentexpr' in Insert mode" },
    { 'copyindent', 'copy whitespace for indenting from previous line' },
    { 'preserveindent', 'preserve kind of whitespace when changing indent' },
    { 'lisp', 'enable lisp mode' },
    { 'lispwords', 'words that change how lisp indenting works' },
    { 'lispoptions', 'options for Lisp indenting' },
  },
  {
    header = 'folding',
    { 'foldenable', 'unset to display all folds open' },
    { 'foldlevel', 'folds with a level higher than this number will be closed' },
    { 'foldlevelstart', "value for 'foldlevel' when starting to edit a file" },
    { 'foldcolumn', 'width of the column used to indicate folds' },
    { 'foldtext', 'expression used to display the text of a closed fold' },
    { 'foldclose', 'set to "all" to close a fold when the cursor leaves it' },
    { 'foldopen', 'specifies for which commands a fold will be opened' },
    { 'foldminlines', 'minimum number of screen lines for a fold to be closed' },
    { 'foldmethod', 'folding type: "manual", "indent", "expr", "marker",\n"syntax" or "diff"' },
    { 'foldexpr', 'expression used when \'foldmethod\' is "expr"' },
    { 'foldignore', 'used to ignore lines when \'foldmethod\' is "indent"' },
    { 'foldmarker', 'markers used when \'foldmethod\' is "marker"' },
    { 'foldnestmax', 'maximum fold depth for when \'foldmethod\' is "indent" or "syntax"' },
  },
  {
    header = 'diff mode',
    { 'diff', 'use diff mode for the current window' },
    { 'diffopt', 'options for using diff mode' },
    { 'diffexpr', 'expression used to obtain a diff file' },
    { 'diffanchors', 'list of addresses for anchoring a diff' },
    { 'patchexpr', 'expression used to patch a file' },
  },
  {
    header = 'mapping',
    { 'maxmapdepth', 'maximum depth of mapping' },
    { 'timeout', 'allow timing out halfway into a mapping' },
    { 'ttimeout', 'allow timing out halfway into a key code' },
    { 'timeoutlen', "time in msec for 'timeout'" },
    { 'ttimeoutlen', "time in msec for 'ttimeout'" },
  },
  {
    header = 'reading and writing files',
    { 'modeline', 'enable using settings from modelines when reading a file' },
    { 'modelineexpr', 'allow setting expression options from a modeline' },
    { 'modelines', 'number of lines to check for modelines' },
    { 'binary', 'binary file editing' },
    { 'endofline', 'last line in the file has an end-of-line' },
    { 'endoffile', 'last line in the file followed by CTRL-Z' },
    { 'fixendofline', 'fixes missing end-of-line at end of text file' },
    { 'bomb', 'prepend a Byte Order Mark to the file' },
    { 'fileformat', 'end-of-line format: "dos", "unix" or "mac"' },
    { 'fileformats', 'list of file formats to look for when editing a file' },
    { 'write', 'writing files is allowed' },
    { 'writebackup', 'write a backup file before overwriting a file' },
    { 'backup', 'keep a backup after overwriting a file' },
    { 'backupskip', 'patterns that specify for which files a backup is not made' },
    { 'backupcopy', 'whether to make the backup as a copy or rename the existing file' },
    { 'backupdir', 'list of directories to put backup files in' },
    { 'backupext', 'file name extension for the backup file' },
    { 'autowrite', 'automatically write a file when leaving a modified buffer' },
    { 'autowriteall', "as 'autowrite', but works with more commands" },
    { 'writeany', 'always write without asking for confirmation' },
    { 'autoread', 'automatically read a file when it was modified outside of Vim' },
    { 'patchmode', 'keep oldest version of a file; specifies file name extension' },
    { 'fsync', 'forcibly sync the file to disk after writing it' },
  },
  {
    header = 'the swap file',
    { 'directory', 'list of directories for the swap file' },
    { 'swapfile', 'use a swap file for this buffer' },
    { 'updatecount', 'number of characters typed to cause a swap file update' },
    { 'updatetime', 'time in msec after which the swap file will be updated' },
  },
  {
    header = 'command line editing',
    { 'history', 'how many command lines are remembered' },
    { 'wildchar', 'key that triggers command-line expansion' },
    { 'wildcharm', "like 'wildchar' but can also be used in a mapping" },
    { 'wildmode', 'specifies how command line completion works' },
    { 'wildoptions', 'empty or "tagfile" to list file name of matching tags' },
    { 'suffixes', 'list of file name extensions that have a lower priority' },
    { 'suffixesadd', 'list of file name extensions added when searching for a file' },
    { 'wildignore', 'list of patterns to ignore files for file name completion' },
    { 'fileignorecase', 'ignore case when using file names' },
    { 'wildignorecase', 'ignore case when completing file names' },
    { 'wildmenu', 'command-line completion shows a list of matches' },
    { 'cedit', 'key used to open the command-line window' },
    { 'cmdwinheight', 'height of the command-line window' },
  },
  {
    header = 'executing external commands',
    { 'shell', 'name of the shell program used for external commands' },
    { 'shellquote', 'character(s) to enclose a shell command in' },
    { 'shellxquote', "like 'shellquote' but include the redirection" },
    { 'shellxescape', "characters to escape when 'shellxquote' is (" },
    { 'shellcmdflag', "argument for 'shell' to execute a command" },
    { 'shellredir', 'used to redirect command output to a file' },
    { 'shelltemp', 'use a temp file for shell commands instead of using a pipe' },
    { 'equalprg', 'program used for "=" command' },
    { 'formatprg', 'program used to format lines with "gq" command' },
    { 'keywordprg', 'program used for the "K" command' },
    { 'warn', 'warn when using a shell command and a buffer has changes' },
  },
  {
    header = 'running make and jumping to errors (quickfix)',
    { 'errorfile', 'name of the file that contains error messages' },
    { 'errorformat', 'list of formats for error messages' },
    { 'makeprg', 'program used for the ":make" command' },
    { 'shellpipe', 'string used to put the output of ":make" in the error file' },
    { 'makeef', "name of the errorfile for the 'makeprg' command" },
    { 'grepprg', 'program used for the ":grep" command' },
    { 'grepformat', "list of formats for output of 'grepprg'" },
    { 'makeencoding', 'encoding of the ":make" and ":grep" output' },
    { 'quickfixtextfunc', 'function to display text in the quickfix window' },
  },
  {
    header = 'system specific',
    { 'shellslash', 'use forward slashes in file names; for Unix-like shells' },
    { 'completeslash', 'specifies slash/backslash used for completion' },
  },
  {
    header = 'language specific',
    { 'isfname', 'specifies the characters in a file name' },
    { 'isident', 'specifies the characters in an identifier' },
    { 'iskeyword', 'specifies the characters in a keyword' },
    { 'isprint', 'specifies printable characters' },
    { 'quoteescape', 'specifies escape characters in a string' },
    { 'rightleft', 'display the buffer right-to-left' },
    { 'rightleftcmd', 'when to edit the command-line right-to-left' },
    { 'revins', 'insert characters backwards' },
    { 'allowrevins', "allow CTRL-_ in Insert and Command-line mode to toggle 'revins'" },
    { 'arabic', 'prepare for editing Arabic text' },
    { 'arabicshape', 'perform shaping of Arabic characters' },
    { 'termbidi', 'terminal will perform bidi handling' },
    { 'keymap', 'name of a keyboard mapping' },
    { 'langmap', 'list of characters that are translated in Normal mode' },
    { 'langremap', "apply 'langmap' to mapped characters" },
    { 'iminsert', 'in Insert mode: 1: use :lmap; 2: use IM; 0: neither' },
    { 'imsearch', 'entering a search pattern: 1: use :lmap; 2: use IM; 0: neither' },
  },
  {
    header = 'multi-byte characters',
    { 'fileencoding', 'character encoding for the current file' },
    { 'fileencodings', 'automatically detected character encodings' },
    { 'charconvert', 'expression used for character encoding conversion' },
    { 'delcombine', 'delete combining (composing) characters on their own' },
    { 'ambiwidth', 'width of ambiguous width characters' },
    { 'emoji', 'emoji characters are full width' },
  },
  {
    header = 'various',
    { 'virtualedit', 'when to use virtual editing: "block", "insert", "all"\nand/or "onemore"' },
    { 'eventignore', 'list of autocommand events which are to be ignored' },
    { 'eventignorewin', 'list of autocommand events which are to be ignored in a window' },
    { 'loadplugins', 'load plugin scripts when starting up' },
    { 'exrc', 'enable reading .vimrc/.exrc/.gvimrc in the current directory' },
    { 'maxfuncdepth', 'maximum depth of function calls' },
    { 'sessionoptions', 'list of words that specifies what to put in a session file' },
    { 'viewoptions', 'list of words that specifies what to save for :mkview' },
    { 'viewdir', 'directory where to store files with :mkview' },
    { 'shada', 'list that specifies what to write in the ShaDa file' },
    { 'shadafile', 'overrides the filename used for shada' },
    { 'bufhidden', "what happens with a buffer when it's no longer in a window" },
    { 'buftype', 'empty, "nofile", "nowrite", "quickfix", etc.: type of buffer' },
    { 'buflisted', 'whether the buffer shows up in the buffer list' },
    { 'debug', 'set to "msg" to see all error messages' },
    { 'signcolumn', 'whether to show the signcolumn' },
    { 'inccommand', 'live preview of substitution' },
    { 'busy', 'buffer is busy' },
    { 'termpastefilter', 'characters removed when pasting into terminal window' },
    { 'scrollback', 'number of lines kept beyond the visible screen in terminal buffer' },
    { 'ttyfast', 'assume terminal responds quickly, enabling more features' },
    { 'packlockfile', 'sets the path used for vim.pack lockfile' },
  },
}

local local_to_window = '(local to window)'
local local_to_buffer = '(local to buffer)'
local local_to_tabpage = '(local to tabpage)'
local global_or_local_to_buffer = '(global or local to buffer)'
local global_or_local_to_window = '(global or local to window)'
local global_or_local_to_tabpage = '(global or local to tabpage)'

local lines = {
  '" Each "set" line shows the current value of an option (on the left).',
  '" Hit <Enter> on a "set" line to execute it.',
  '"            A boolean option will be toggled.',
  '"            For other options you can edit the value before hitting <Enter>.',
  '" Hit <Enter> on a help line to open a help window on this option.',
  '" Hit <Enter> on an index line to jump there.',
  '" Hit <Space> on a "set" line to refresh it.',
  '',
}

for header_number, options in ipairs(options_list) do
  table.insert(lines, ('%2d %s'):format(header_number, options.header))
end
table.insert(lines, '')

for header_number, options in ipairs(options_list) do
  table.insert(lines, '')
  table.insert(lines, ('%2d %s'):format(header_number, options.header))
  table.insert(lines, '')
  for _, opt_desc_and_name in ipairs(options) do
    local name, desc = unpack(opt_desc_and_name)

    vim.list_extend(
      lines,
      vim.split(
        ('%s%s\t%s'):format(name, #name >= 15 and '\n' or '', desc:gsub('\n', '\n\t')),
        '\n'
      )
    )

    local info = vim.api.nvim_get_option_info2(name, {})

    if info.scope == 'buf' and info.global_local then
      table.insert(lines, '\t' .. global_or_local_to_buffer)
    elseif info.scope == 'win' and info.global_local then
      table.insert(lines, '\t' .. global_or_local_to_window)
    elseif info.scope == 'tab' and info.global_local then
      table.insert(lines, '\t' .. global_or_local_to_tabpage)
    elseif info.scope == 'buf' then
      table.insert(lines, '\t' .. local_to_buffer)
    elseif info.scope == 'win' then
      table.insert(lines, '\t' .. local_to_window)
    elseif info.scope == 'tab' then
      table.insert(lines, '\t' .. local_to_tabpage)
    end

    local shortname = info.shortname or name
    if shortname == '' then
      shortname = name
    end

    if info.type == 'boolean' then
      if vim.o[name] then
        table.insert(lines, (' \tset %s\tno%s'):format(shortname, shortname))
      else
        table.insert(lines, (' \tset no%s\t%s'):format(shortname, shortname))
      end
    else
      local value = vim.o[name] --[[@as string]]
      table.insert(lines, (' \tset %s=%s'):format(shortname, value))
    end
  end
end

--- An optwin buffer has 5 types of lines (given pattern):
--- '^".*'       : comment (other)
--- '^ *[0-9]+'  : header (header)
--- '^[^\ts].*'  : option header + description (opt-desc)
--- '^\t.*'      : description continuation (desc-cont)
--- '^ \tset .*' : option set (set)
---
---@param line string
---@return 'set'|'opt-desc'|'desc-cont'|'header'|'other'
local function line_get_type(line)
  if line:find('^ \tset ') then
    return 'set'
  elseif line:find('^%s-[0-9]') then
    return 'header'
  elseif line:find('^\t') then
    return 'desc-cont'
  elseif line:find('^[a-z]') then
    return 'opt-desc'
  end
  return 'other'
end

---@return integer
local function find_window_to_have_options_in()
  local wins = vim.api.nvim_tabpage_list_wins(0)
  --- @param win integer
  --- @return integer # Window number, 0 if not in this tab page.
  local function winnr(win)
    return vim.iter(ipairs(wins)):find(function(_, w)
      return w == win
    end) or 0
  end
  --- @param nr integer Window number, 0 for the current window.
  local function is_help(nr)
    local win = nr == 0 and vim.api.nvim_get_current_win() or assert(wins[nr])
    return vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'help'
  end
  local thiswin = winnr(vim.api.nvim_get_current_win())
  local altwin = winnr(vim.api.nvim_tabpage_get_prev_win(0))

  if is_help(altwin) then
    altwin = altwin + 1
    if altwin == thiswin then
      altwin = altwin + 1
    end
  end

  if altwin == 0 or altwin == thiswin or #wins < altwin or is_help(altwin) then
    return assert(wins[thiswin])
  end

  return assert(wins[altwin])
end

local function update_current_line()
  local line = vim.api.nvim_get_current_line()
  if line_get_type(line) ~= 'set' then
    return
  end

  ---@type string
  local name
  if line:find('=') then
    name = assert(line:match('^ \tset (.-)='))
  else
    name = assert(line:match('^ \tset ([a-z]*)')):gsub('^no', '') --[[@as string]]
  end

  local info = vim.api.nvim_get_option_info2(name, {})

  ---@type any
  local value
  if info.global_local or info.scope == 'global' or info.scope == 'tab' then
    value = vim.o[name] --[[@as any]]
  else
    local win = find_window_to_have_options_in()

    value = vim._with({
      win = win,
    }, function()
      return vim.o[name]
    end)
  end

  if info.type == 'boolean' then
    if value then
      vim.api.nvim_set_current_line((' \tset %s\tno%s'):format(name, name))
    else
      vim.api.nvim_set_current_line((' \tset no%s\t%s'):format(name, name))
    end
  else
    vim.api.nvim_set_current_line((' \tset %s=%s'):format(name, value))
  end
end

local function current_line_set_option()
  local line = vim.api.nvim_get_current_line()
  if line_get_type(line) ~= 'set' then
    return
  end

  ---@type string?
  local name
  ---@type string|boolean|integer?
  local value
  if line:find('=') then
    name, value = line:match('^ \tset (.-)=(.*)')
  else
    local option = assert(line:match('^ \tset ([a-z]*)'))
    name = option:gsub('^no', '') --[[@as string]]
    value = vim.startswith(option, 'no')
  end
  assert(name and value ~= nil)

  local info = vim.api.nvim_get_option_info2(name, {})

  if info.type == 'number' then
    value = vim._assert_integer(value)
  end

  if info.global_local or info.scope == 'global' or info.scope == 'tab' then
    ---@diagnostic disable-next-line: no-unknown
    vim.o[name] = value
  else
    local win = find_window_to_have_options_in()

    vim._with({
      win = win,
    }, function()
      ---@diagnostic disable-next-line: no-unknown
      vim.o[name] = value
    end)
  end

  update_current_line()
end

local buf = vim.api.nvim_buf_find('nvim-optwin://optwin', {})
if buf > 0 then
  local winids = vim.api.nvim_buf_get_wins(buf, {})
  if #winids > 0 then
    vim.api.nvim_set_current_win(winids[1])
    return
  end

  vim.cmd((vim.env.OPTWIN_CMD or '') .. ' new nvim-optwin://optwin')
else
  vim.cmd((vim.env.OPTWIN_CMD or '') .. ' new nvim-optwin://optwin')

  buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].tabstop = 15
  vim.bo[buf].buftype = 'nofile'
  vim.api.nvim_buf_set_lines(buf, 0, -1, true, lines)

  vim.bo[buf].filetype = 'vim'
  vim.cmd [[
  syn match optwinHeader "^ \=[0-9].*"
  syn match optwinName "^[a-z]*\t" nextgroup=optwinComment
  syn match optwinComment ".*" contained
  syn match optwinComment "^\t.*"
  if !exists("did_optwin_syntax_inits")
    let did_optwin_syntax_inits = 1
    hi link optwinHeader Title
    hi link optwinName Identifier
    hi link optwinComment Comment
  endif
  ]]

  vim.keymap.set({ 'n', 'i' }, '<CR>', function()
    local pos =
      vim.api.nvim_win_search(0, '^[^\t]', { backward = true, accept_pos = true, wrap = false })
    local line = pos[1] and vim.api.nvim_buf_get_lines(0, pos[1] - 1, pos[1], true)[1] or ''

    local line_type = line_get_type(line)

    if line_type == 'set' then
      current_line_set_option()
    elseif line_type == 'header' then
      local found = vim.api.nvim_win_search(0, line, { wrap = true })
      if found[1] then
        vim.api.nvim_win_set_cursor(0, found)
      end
    elseif line_type == 'opt-desc' then
      local name = assert(line:match('[^\t]*'))
      vim.cmd.help(("'%s'"):format(name))
    end
  end, { buf = buf })

  vim.keymap.set({ 'n', 'i' }, '<space>', update_current_line, { buf = buf })
end

vim.cmd '1'
