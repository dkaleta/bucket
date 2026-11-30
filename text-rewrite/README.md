# Custom Rewrite

Custom Rewrite is a native macOS Service that sends the selected text and your rewrite instructions to OpenAI and returns plain text to the same editor. It requires macOS 14 or later.

## Build and set up

From this directory, build the shared scheme with Xcode 16 or later.

```sh
xcodebuild -project 'Custom Rewrite.xcodeproj' \
  -scheme 'Custom Rewrite' -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath .build build
```

1. Copy `.build/Build/Products/Release/Custom Rewrite.app` to `/Applications` or `~/Applications`, then open the installed copy once to register its Service.
2. Choose **Custom Rewrite → Settings…** or press **⌘,**. Enter your OpenAI API key and choose **Save Settings**. The default model is `gpt-6-luna`. Change the model ID or instructions here whenever needed. The API key is stored in Keychain.
3. To enable either Service or assign a shortcut, go to **System Settings → Keyboard → Keyboard Shortcuts → Services** and find **Rewrite** or **Rewrite keeping style**.

## Rewrite a selection

Select text in an editable field, then right-click and open **Services**.

- **Rewrite** uses your saved rewrite instructions.
- **Rewrite keeping style** adds instructions to preserve your casual phrasing, capitalization, quotes, punctuation, and shorthand while making light grammar and clarity edits.

Both commands replace the selection directly. Use the editor’s Undo command to restore it.
