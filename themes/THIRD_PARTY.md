# Third-party themes

monochrome-dark and monochrome-light, with their wallpapers, are Skein's own.

The themes added from Omarchy (everything in this directory except rose-pine-darker, rose-pine-lighter, monochrome-dark and monochrome-light) come from https://github.com/basecamp/omarchy (themes/), MIT licensed:

    Copyright (c) David Heinemeier Hansson
    
    Permission is hereby granted, free of charge, to any person obtaining
    a copy of this software and associated documentation files (the
    "Software"), to deal in the Software without restriction, including
    without limitation the rights to use, copy, modify, merge, publish,
    distribute, sublicense, and/or sell copies of the Software, and to
    permit persons to whom the Software is furnished to do so, subject to
    the following conditions:
    
    The above copyright notice and this permission notice shall be
    included in all copies or substantial portions of the Software.
    
    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
    EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
    MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
    NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
    LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
    OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
    WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Third-party fonts

The Geist fonts in default/fonts/ come from https://github.com/vercel/geist-font (release v1.10.0), copyright The Geist Project Authors, under the SIL Open Font License 1.1: see default/fonts/OFL.txt.

# Third-party cursors

The Capitaine cursors in default/cursors/capitaine-cursors/ come from https://github.com/keeferrourke/capitaine-cursors (which holds the SVG sources), copyright Keefer Rourke and others, based on KDE Breeze, under the GNU LGPL 3 or later: see default/cursors/capitaine-cursors/COPYING. The files are those of the Arch package capitaine-cursors 4-3, changed only by removing the images of sizes above 72.

# Third-party Neovim setup

default/nvchad/ starts from https://github.com/NvChad/starter, in the public domain (default/nvchad/LICENSE, the Unlicense). NvChad itself and the other plugins are not part of Skein: Neovim downloads them.

# Third-party prompt

default/themed/starship.toml.tpl is ported from https://github.com/end-4/dots-hyprland (dots/.config/starship.toml), copyright end-4 and contributors, under the GNU GPL 3.0 only: see default/themed/COPYING.starship. It is changed to take the theme's colors and to hold only the modules the prompt shows. That file and what is generated from it keep the GPL; the rest of Skein is MIT.

# Third-party Zsh plugins

In default/zsh/plugins/, unchanged. Each keeps only the files used at run time and its licence: images, tests, documentation, CI files and, for fzf-tab, the sources of its optional binary module are removed.

| Folder | Source | Commit | Licence | Also removed |
|---|---|---|---|---|
| fzf-tab | https://github.com/Aloxaf/fzf-tab | 24105b15714bfec37989ed5c5b6e60f572253019 | MIT (`LICENSE`; lib/zsh-ls-colors has its own) | modules/, lib/-ftb-build-module |
| zsh-autosuggestions | https://github.com/zsh-users/zsh-autosuggestions | 85919cd1ffa7d2d5412f6d3fe437ebdbeeec4fc5 | MIT (`LICENSE`) | src/ (already built into the main file), spec/ |
| zsh-history-substring-search | https://github.com/zsh-users/zsh-history-substring-search | 14c8d2e0ffaee98f2df9850b19944f32546fdea5 | BSD 3-Clause (header of zsh-history-substring-search.zsh) | README |
| zsh-vi-mode | https://github.com/jeffreytse/zsh-vi-mode | d68a5186cdba5d1ddbc8ca8e3b9d4996f3cb2a73 | MIT (`LICENSE`) | README and guides, packs/, examples/, tests/, Makefile |
| fast-syntax-highlighting | https://github.com/zdharma-continuum/fast-syntax-highlighting | 3d574ccf48804b10dca52625df13da5edae7f553 | BSD 3-Clause (`LICENSE`) | README and guides |
