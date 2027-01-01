/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The newer open and save dialogs, which a program gets as COM objects.  One
   of ours keeps Wine's object and hands everything on to it; it remembers
   what the program sets, and only Show and what follows from it differ.  A
   program that adds its own controls is given Wine's dialog. */

#define COBJMACROS
#define INITGUID
#include "PanelInside.h"
#include <initguid.h>
#include <shobjidl.h>
#include <shlobj.h>

enum { mostListeners = 8 };

typedef HRESULT(WINAPI *GetClassObject)(REFCLSID, REFIID, void **);
typedef LPITEMIDLIST(WINAPI *SimpleList)(const WCHAR *);

struct Filter {
    WCHAR *name;
    WCHAR *patterns;
};

struct Dialog {
    IFileDialog object;
    LONG references;
    BOOL saving;
    IFileDialog *wine;
    BOOL customized;
    WCHAR *title;
    WCHAR *prompt;
    WCHAR *name;
    WCHAR *extension;
    WCHAR *folder;
    WCHAR *defaultFolder;
    struct Filter *filters;
    UINT filterCount;
    IFileDialogEvents *listeners[mostListeners];
    DWORD cookies[mostListeners];
    /* Of our panel, NULL when the last dialog was Wine's or was canceled. */
    IShellItemArray *results;
    BOOL closed;
    HRESULT closeResult;
};

struct Factory {
    IClassFactory object;
    const CLSID *class;
    BOOL saving;
};

static const IFileOpenDialogVtbl openFunctions;
static const IFileSaveDialogVtbl saveFunctions;

/* The default folder is only for the first time; later the panel opens where
   the person was last. */
static LONG choseBefore;

static struct Dialog *dialogOf(void *object)
{
    return CONTAINING_RECORD(object, struct Dialog, object);
}

static WCHAR *copyOf(const WCHAR *text)
{
    SIZE_T size = text != NULL ? ((SIZE_T)lstrlenW(text) + 1) * sizeof(WCHAR) : 0;
    WCHAR *copy = size > 0 ? allocate(size) : NULL;
    if (copy != NULL) {
        memcpy(copy, text, size);
    }
    return copy;
}

static void keep(WCHAR **place, WCHAR *text)
{
    release(*place);
    *place = text;
}

static WCHAR *pathOfItem(IShellItem *item)
{
    WCHAR *path = NULL;
    if (item == NULL || FAILED(IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &path))) {
        return NULL;
    }
    WCHAR *copy = copyOf(path);
    CoTaskMemFree(path);
    return copy;
}

static void forgetResults(struct Dialog *dialog)
{
    if (dialog->results != NULL) {
        IShellItemArray_Release(dialog->results);
        dialog->results = NULL;
    }
}

static void forgetFilters(struct Dialog *dialog)
{
    for (UINT i = 0; i < dialog->filterCount; i++) {
        release(dialog->filters[i].name);
        release(dialog->filters[i].patterns);
    }
    release(dialog->filters);
    dialog->filters = NULL;
    dialog->filterCount = 0;
}

#pragma mark - The object

static ULONG STDMETHODCALLTYPE addReference(IFileDialog *this)
{
    return (ULONG)InterlockedIncrement(&dialogOf(this)->references);
}

static ULONG STDMETHODCALLTYPE removeReference(IFileDialog *this)
{
    struct Dialog *dialog = dialogOf(this);
    LONG left = InterlockedDecrement(&dialog->references);
    if (left == 0) {
        forgetResults(dialog);
        forgetFilters(dialog);
        for (int i = 0; i < mostListeners; i++) {
            if (dialog->listeners[i] != NULL) {
                IFileDialogEvents_Release(dialog->listeners[i]);
            }
        }
        release(dialog->title);
        release(dialog->prompt);
        release(dialog->name);
        release(dialog->extension);
        release(dialog->folder);
        release(dialog->defaultFolder);
        IFileDialog_Release(dialog->wine);
        release(dialog);
    }
    return (ULONG)left;
}

static HRESULT STDMETHODCALLTYPE queryInterface(IFileDialog *this, REFIID identifier, void **result)
{
    struct Dialog *dialog = dialogOf(this);
    if (result == NULL) {
        return E_POINTER;
    }
    if (IsEqualIID(identifier, &IID_IUnknown) || IsEqualIID(identifier, &IID_IModalWindow)
        || IsEqualIID(identifier, &IID_IFileDialog)
        || IsEqualIID(identifier, dialog->saving ? &IID_IFileSaveDialog : &IID_IFileOpenDialog)) {
        *result = this;
        addReference(this);
        return S_OK;
    }
    HRESULT status = IFileDialog_QueryInterface(dialog->wine, identifier, result);
    if (SUCCEEDED(status) && IsEqualIID(identifier, &IID_IFileDialogCustomize)) {
        dialog->customized = TRUE;
    }
    return status;
}

#pragma mark - What the program sets

static HRESULT STDMETHODCALLTYPE setFileTypes(IFileDialog *this, UINT count, const COMDLG_FILTERSPEC *types)
{
    struct Dialog *dialog = dialogOf(this);
    HRESULT status = IFileDialog_SetFileTypes(dialog->wine, count, types);
    if (FAILED(status) || count == 0) {
        return status;
    }
    forgetFilters(dialog);
    dialog->filters = allocate(count * sizeof(struct Filter));
    if (dialog->filters == NULL) {
        return E_OUTOFMEMORY;
    }
    dialog->filterCount = count;
    for (UINT i = 0; i < count; i++) {
        dialog->filters[i].name = copyOf(types[i].pszName);
        dialog->filters[i].patterns = copyOf(types[i].pszSpec);
    }
    return status;
}

static HRESULT STDMETHODCALLTYPE setFileTypeIndex(IFileDialog *this, UINT index)
{
    return IFileDialog_SetFileTypeIndex(dialogOf(this)->wine, index);
}

static HRESULT STDMETHODCALLTYPE getFileTypeIndex(IFileDialog *this, UINT *index)
{
    return IFileDialog_GetFileTypeIndex(dialogOf(this)->wine, index);
}

static HRESULT STDMETHODCALLTYPE advise(IFileDialog *this, IFileDialogEvents *events, DWORD *cookie)
{
    struct Dialog *dialog = dialogOf(this);
    HRESULT status = IFileDialog_Advise(dialog->wine, events, cookie);
    if (FAILED(status)) {
        return status;
    }
    for (int i = 0; i < mostListeners; i++) {
        if (dialog->listeners[i] == NULL) {
            dialog->listeners[i] = events;
            dialog->cookies[i] = *cookie;
            IFileDialogEvents_AddRef(events);
            return status;
        }
    }
    IFileDialog_Unadvise(dialog->wine, *cookie);
    return E_OUTOFMEMORY;
}

static HRESULT STDMETHODCALLTYPE unadvise(IFileDialog *this, DWORD cookie)
{
    struct Dialog *dialog = dialogOf(this);
    for (int i = 0; i < mostListeners; i++) {
        if (dialog->listeners[i] != NULL && dialog->cookies[i] == cookie) {
            IFileDialogEvents_Release(dialog->listeners[i]);
            dialog->listeners[i] = NULL;
        }
    }
    return IFileDialog_Unadvise(dialog->wine, cookie);
}

static HRESULT STDMETHODCALLTYPE setOptions(IFileDialog *this, FILEOPENDIALOGOPTIONS options)
{
    return IFileDialog_SetOptions(dialogOf(this)->wine, options);
}

static HRESULT STDMETHODCALLTYPE getOptions(IFileDialog *this, FILEOPENDIALOGOPTIONS *options)
{
    return IFileDialog_GetOptions(dialogOf(this)->wine, options);
}

static HRESULT STDMETHODCALLTYPE setDefaultFolder(IFileDialog *this, IShellItem *item)
{
    struct Dialog *dialog = dialogOf(this);
    keep(&dialog->defaultFolder, pathOfItem(item));
    return IFileDialog_SetDefaultFolder(dialog->wine, item);
}

static HRESULT STDMETHODCALLTYPE setFolder(IFileDialog *this, IShellItem *item)
{
    struct Dialog *dialog = dialogOf(this);
    keep(&dialog->folder, pathOfItem(item));
    return IFileDialog_SetFolder(dialog->wine, item);
}

static HRESULT STDMETHODCALLTYPE setFileName(IFileDialog *this, LPCWSTR name)
{
    struct Dialog *dialog = dialogOf(this);
    keep(&dialog->name, copyOf(name));
    return IFileDialog_SetFileName(dialog->wine, name);
}

static HRESULT STDMETHODCALLTYPE setTitle(IFileDialog *this, LPCWSTR title)
{
    struct Dialog *dialog = dialogOf(this);
    keep(&dialog->title, copyOf(title));
    return IFileDialog_SetTitle(dialog->wine, title);
}

static HRESULT STDMETHODCALLTYPE setOkButtonLabel(IFileDialog *this, LPCWSTR label)
{
    struct Dialog *dialog = dialogOf(this);
    keep(&dialog->prompt, copyOf(label));
    return IFileDialog_SetOkButtonLabel(dialog->wine, label);
}

static HRESULT STDMETHODCALLTYPE setFileNameLabel(IFileDialog *this, LPCWSTR label)
{
    return IFileDialog_SetFileNameLabel(dialogOf(this)->wine, label);
}

static HRESULT STDMETHODCALLTYPE addPlace(IFileDialog *this, IShellItem *item, FDAP place)
{
    return IFileDialog_AddPlace(dialogOf(this)->wine, item, place);
}

static HRESULT STDMETHODCALLTYPE setDefaultExtension(IFileDialog *this, LPCWSTR extension)
{
    struct Dialog *dialog = dialogOf(this);
    keep(&dialog->extension, copyOf(extension));
    return IFileDialog_SetDefaultExtension(dialog->wine, extension);
}

static HRESULT STDMETHODCALLTYPE setClientGuid(IFileDialog *this, REFGUID identifier)
{
    return IFileDialog_SetClientGuid(dialogOf(this)->wine, identifier);
}

static HRESULT STDMETHODCALLTYPE clearClientData(IFileDialog *this)
{
    return IFileDialog_ClearClientData(dialogOf(this)->wine);
}

static HRESULT STDMETHODCALLTYPE setFilter(IFileDialog *this, IShellItemFilter *filter)
{
    return IFileDialog_SetFilter(dialogOf(this)->wine, filter);
}

static HRESULT STDMETHODCALLTYPE closeDialog(IFileDialog *this, HRESULT result)
{
    struct Dialog *dialog = dialogOf(this);
    /* Only while the program is told about our choice; otherwise Wine's. */
    if (dialog->results != NULL) {
        dialog->closed = TRUE;
        dialog->closeResult = result;
        return S_OK;
    }
    return IFileDialog_Close(dialog->wine, result);
}

#pragma mark - What was chosen

static HRESULT STDMETHODCALLTYPE getResult(IFileDialog *this, IShellItem **item)
{
    struct Dialog *dialog = dialogOf(this);
    return dialog->results != NULL ? IShellItemArray_GetItemAt(dialog->results, 0, item)
                                   : IFileDialog_GetResult(dialog->wine, item);
}

static HRESULT STDMETHODCALLTYPE getCurrentSelection(IFileDialog *this, IShellItem **item)
{
    struct Dialog *dialog = dialogOf(this);
    return dialog->results != NULL ? IShellItemArray_GetItemAt(dialog->results, 0, item)
                                   : IFileDialog_GetCurrentSelection(dialog->wine, item);
}

static HRESULT STDMETHODCALLTYPE getFolder(IFileDialog *this, IShellItem **folder)
{
    struct Dialog *dialog = dialogOf(this);
    IShellItem *item = NULL;
    if (dialog->results == NULL) {
        return IFileDialog_GetFolder(dialog->wine, folder);
    }
    HRESULT status = IShellItemArray_GetItemAt(dialog->results, 0, &item);
    if (SUCCEEDED(status)) {
        status = IShellItem_GetParent(item, folder);
        IShellItem_Release(item);
    }
    return status;
}

static HRESULT STDMETHODCALLTYPE getFileName(IFileDialog *this, LPWSTR *name)
{
    struct Dialog *dialog = dialogOf(this);
    IShellItem *item = NULL;
    if (dialog->results == NULL) {
        return IFileDialog_GetFileName(dialog->wine, name);
    }
    HRESULT status = IShellItemArray_GetItemAt(dialog->results, 0, &item);
    if (SUCCEEDED(status)) {
        status = IShellItem_GetDisplayName(item, SIGDN_PARENTRELATIVEPARSING, name);
        IShellItem_Release(item);
    }
    return status;
}

static HRESULT copyResults(struct Dialog *dialog, IShellItemArray **items)
{
    IShellItemArray_AddRef(dialog->results);
    *items = dialog->results;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE getResults(IFileOpenDialog *this, IShellItemArray **items)
{
    struct Dialog *dialog = dialogOf(this);
    return dialog->results != NULL ? copyResults(dialog, items)
                                   : IFileOpenDialog_GetResults((IFileOpenDialog *)dialog->wine, items);
}

static HRESULT STDMETHODCALLTYPE getSelectedItems(IFileOpenDialog *this, IShellItemArray **items)
{
    struct Dialog *dialog = dialogOf(this);
    return dialog->results != NULL ? copyResults(dialog, items)
                                   : IFileOpenDialog_GetSelectedItems((IFileOpenDialog *)dialog->wine, items);
}

#pragma mark - Saving only

static HRESULT STDMETHODCALLTYPE setSaveAsItem(IFileSaveDialog *this, IShellItem *item)
{
    struct Dialog *dialog = dialogOf(this);
    WCHAR *path = pathOfItem(item);
    if (path != NULL) {
        int start = 0;
        for (int i = 0; path[i] != 0; i++) {
            if (path[i] == '\\') {
                start = i + 1;
            }
        }
        keep(&dialog->name, copyOf(path + start));
        path[start] = 0;
        keep(&dialog->folder, path);
    }
    return IFileSaveDialog_SetSaveAsItem((IFileSaveDialog *)dialog->wine, item);
}

static HRESULT STDMETHODCALLTYPE setProperties(IFileSaveDialog *this, IPropertyStore *store)
{
    return IFileSaveDialog_SetProperties((IFileSaveDialog *)dialogOf(this)->wine, store);
}

static HRESULT STDMETHODCALLTYPE setCollectedProperties(IFileSaveDialog *this, IPropertyDescriptionList *list,
                                                        BOOL append)
{
    return IFileSaveDialog_SetCollectedProperties((IFileSaveDialog *)dialogOf(this)->wine, list, append);
}

static HRESULT STDMETHODCALLTYPE getProperties(IFileSaveDialog *this, IPropertyStore **store)
{
    return IFileSaveDialog_GetProperties((IFileSaveDialog *)dialogOf(this)->wine, store);
}

static HRESULT STDMETHODCALLTYPE applyProperties(IFileSaveDialog *this, IShellItem *item, IPropertyStore *store,
                                                 HWND window, IFileOperationProgressSink *sink)
{
    return IFileSaveDialog_ApplyProperties((IFileSaveDialog *)dialogOf(this)->wine, item, store, window, sink);
}

#pragma mark - Showing

static void addDialog(struct Question *question, struct Dialog *dialog, FILEOPENDIALOGOPTIONS options)
{
    BOOL folders = (options & FOS_PICKFOLDERS) != 0;
    addText(question, "Mode");
    addText(question, folders ? "ChooseFolder" : dialog->saving ? "Save" : "Open");
    if (dialog->title != NULL) {
        add(question, "Title", dialog->title);
    }
    if (dialog->prompt != NULL) {
        add(question, "Prompt", dialog->prompt);
    }
    if (dialog->name != NULL && !folders) {
        add(question, "File", dialog->name);
    }
    if ((dialog->folder == NULL || !addFolder(question, dialog->folder)) && dialog->defaultFolder != NULL
        && choseBefore == 0) {
        addFolder(question, dialog->defaultFolder);
    }
    if (!folders) {
        UINT index = 0;
        for (UINT i = 0; i < dialog->filterCount; i++) {
            add(question, "FilterName", dialog->filters[i].name != NULL ? dialog->filters[i].name : L"");
            add(question, "FilterPatterns", dialog->filters[i].patterns != NULL ? dialog->filters[i].patterns : L"");
        }
        if (SUCCEEDED(IFileDialog_GetFileTypeIndex(dialog->wine, &index))) {
            addNumber(question, "FilterIndex", index);
        }
    }
    if (dialog->extension != NULL) {
        add(question, "DefaultExtension", dialog->extension);
    }
    addNumber(question, "Multiple", (options & FOS_ALLOWMULTISELECT) != 0);
    addNumber(question, "Overwrite", (options & FOS_OVERWRITEPROMPT) != 0);
}

static HRESULT listOfPath(struct Dialog *dialog, const char *path, LPITEMIDLIST *list)
{
    WCHAR *converted = windowsPath(path);
    if (converted == NULL) {
        return HRESULT_FROM_WIN32(ERROR_INVALID_NAME);
    }
    HRESULT status;
    if (dialog->saving && GetFileAttributesW(converted) == INVALID_FILE_ATTRIBUTES) {
        /* The other functions refuse a file that is not there yet. */
        enum { simpleIDListFromPath = 162 };
        SimpleList simpleList = (SimpleList)(void *)GetProcAddress(GetModuleHandleW(L"shell32.dll"),
                                                                   MAKEINTRESOURCEA(simpleIDListFromPath));
        *list = simpleList != NULL ? simpleList(converted) : NULL;
        status = *list != NULL ? S_OK : HRESULT_FROM_WIN32(ERROR_INVALID_NAME);
    } else {
        status = SHParseDisplayName(converted, NULL, list, 0, NULL);
    }
    release(converted);
    return status;
}

static HRESULT storeResults(struct Dialog *dialog, const char *answer)
{
    UINT count = 0;
    for (const char *path = nextValue(answer, "Path", NULL); path != NULL; path = nextValue(answer, "Path", path)) {
        count++;
    }
    LPITEMIDLIST *lists = count > 0 ? allocate(count * sizeof(LPITEMIDLIST)) : NULL;
    if (lists == NULL) {
        return E_OUTOFMEMORY;
    }
    HRESULT status = S_OK;
    UINT done = 0;
    for (const char *path = nextValue(answer, "Path", NULL); path != NULL && SUCCEEDED(status);
         path = nextValue(answer, "Path", path)) {
        status = listOfPath(dialog, path, &lists[done]);
        if (SUCCEEDED(status)) {
            done++;
        }
    }
    if (SUCCEEDED(status)) {
        status = SHCreateShellItemArrayFromIDLists(count, (LPCITEMIDLIST *)lists, &dialog->results);
    }
    while (done > 0) {
        CoTaskMemFree(lists[--done]);
    }
    release(lists);
    const char *index = nextValue(answer, "FilterIndex", NULL);
    if (SUCCEEDED(status) && index != NULL) {
        UINT number = 0;
        for (; *index >= '0' && *index <= '9'; index++) {
            number = number * 10 + (UINT)(*index - '0');
        }
        IFileDialog_SetFileTypeIndex(dialog->wine, number);
    }
    return status;
}

/* The program may refuse the choice, for which it looks at the results. */
static BOOL isAccepted(struct Dialog *dialog)
{
    for (int i = 0; i < mostListeners; i++) {
        IFileDialogEvents *events = dialog->listeners[i];
        if (events == NULL) {
            continue;
        }
        IFileDialogEvents_AddRef(events);
        HRESULT status = IFileDialogEvents_OnFileOk(events, &dialog->object);
        IFileDialogEvents_Release(events);
        /* Programs leave it out by saying E_NOTIMPL. */
        if (status != S_OK && status != E_NOTIMPL) {
            return FALSE;
        }
    }
    return TRUE;
}

static HRESULT showPanel(struct Dialog *dialog, HWND owner, FILEOPENDIALOGOPTIONS options, BOOL *unavailable)
{
    for (;;) {
        struct Question question;
        char *answer = NULL;
        HRESULT status = HRESULT_FROM_WIN32(ERROR_CANCELLED);
        if (!beginQuestion(&question)) {
            return E_OUTOFMEMORY;
        }
        forgetResults(dialog);
        dialog->closed = FALSE;
        addDialog(&question, dialog, options);
        enum Outcome outcome = askOwner(&question, owner, dialog->title, &answer);
        *unavailable = outcome == outcomeUnavailable;
        if (outcome == outcomeOK) {
            status = storeResults(dialog, answer);
        }
        release(answer);
        if (outcome != outcomeOK || FAILED(status)) {
            return status;
        }
        BOOL accepted = isAccepted(dialog);
        if (dialog->closed) {
            if (FAILED(dialog->closeResult)) {
                forgetResults(dialog);
            }
            return dialog->closeResult;
        }
        if (accepted) {
            InterlockedExchange(&choseBefore, 1);
            return S_OK;
        }
    }
}

static HRESULT STDMETHODCALLTYPE show(IFileDialog *this, HWND owner)
{
    struct Dialog *dialog = dialogOf(this);
    FILEOPENDIALOGOPTIONS options = 0;
    BOOL unavailable = TRUE;
    HRESULT status = IFileDialog_GetOptions(dialog->wine, &options);
    if (SUCCEEDED(status) && !dialog->customized) {
        /* The program may let go of it in what it is told. */
        addReference(this);
        status = showPanel(dialog, owner, options, &unavailable);
        removeReference(this);
        if (!unavailable) {
            return status;
        }
    }
    forgetResults(dialog);
    return IFileDialog_Show(dialog->wine, owner);
}

#define DIALOG_FUNCTIONS(Type) \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, REFIID, void **))queryInterface, \
    (ULONG(STDMETHODCALLTYPE *)(Type *))addReference, \
    (ULONG(STDMETHODCALLTYPE *)(Type *))removeReference, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, HWND))show, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, UINT, const COMDLG_FILTERSPEC *))setFileTypes, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, UINT))setFileTypeIndex, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, UINT *))getFileTypeIndex, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IFileDialogEvents *, DWORD *))advise, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, DWORD))unadvise, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, FILEOPENDIALOGOPTIONS))setOptions, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, FILEOPENDIALOGOPTIONS *))getOptions, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IShellItem *))setDefaultFolder, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IShellItem *))setFolder, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IShellItem **))getFolder, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IShellItem **))getCurrentSelection, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, LPCWSTR))setFileName, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, LPWSTR *))getFileName, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, LPCWSTR))setTitle, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, LPCWSTR))setOkButtonLabel, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, LPCWSTR))setFileNameLabel, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IShellItem **))getResult, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IShellItem *, FDAP))addPlace, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, LPCWSTR))setDefaultExtension, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, HRESULT))closeDialog, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, REFGUID))setClientGuid, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *))clearClientData, \
    (HRESULT(STDMETHODCALLTYPE *)(Type *, IShellItemFilter *))setFilter

static const IFileOpenDialogVtbl openFunctions = {
    DIALOG_FUNCTIONS(IFileOpenDialog), getResults, getSelectedItems
};

static const IFileSaveDialogVtbl saveFunctions = {
    DIALOG_FUNCTIONS(IFileSaveDialog), setSaveAsItem, setProperties, setCollectedProperties, getProperties,
    applyProperties
};

#pragma mark - Making them

static HRESULT STDMETHODCALLTYPE factoryQueryInterface(IClassFactory *this, REFIID identifier, void **result)
{
    if (result == NULL) {
        return E_POINTER;
    }
    BOOL known = IsEqualIID(identifier, &IID_IUnknown) || IsEqualIID(identifier, &IID_IClassFactory);
    *result = known ? this : NULL;
    return known ? S_OK : E_NOINTERFACE;
}

/* The factories are static. */
static ULONG STDMETHODCALLTYPE factoryReference(IClassFactory *this)
{
    (void)this;
    return 1;
}

static HRESULT STDMETHODCALLTYPE createInstance(IClassFactory *this, IUnknown *outer, REFIID identifier, void **result)
{
    struct Factory *factory = CONTAINING_RECORD(this, struct Factory, object);
    IClassFactory *wineFactory = NULL;
    if (result == NULL) {
        return E_POINTER;
    }
    *result = NULL;
    if (outer != NULL) {
        return CLASS_E_NOAGGREGATION;
    }
    HRESULT status = ((GetClassObject)(void *)original("DllGetClassObject"))(factory->class, &IID_IClassFactory,
                                                                            (void **)&wineFactory);
    if (FAILED(status)) {
        return status;
    }
    struct Dialog *dialog = allocate(sizeof(struct Dialog));
    status = dialog == NULL ? E_OUTOFMEMORY
        : IClassFactory_CreateInstance(wineFactory, NULL, factory->saving ? &IID_IFileSaveDialog : &IID_IFileOpenDialog,
                                       (void **)&dialog->wine);
    IClassFactory_Release(wineFactory);
    if (FAILED(status)) {
        release(dialog);
        return status;
    }
    dialog->object.lpVtbl = factory->saving ? (IFileDialogVtbl *)&saveFunctions : (IFileDialogVtbl *)&openFunctions;
    dialog->references = 1;
    dialog->saving = factory->saving;
    status = queryInterface(&dialog->object, identifier, result);
    removeReference(&dialog->object);
    return status;
}

static HRESULT STDMETHODCALLTYPE lockServer(IClassFactory *this, BOOL lock)
{
    (void)this;
    (void)lock;
    return S_OK;
}

static const IClassFactoryVtbl factoryFunctions = {
    factoryQueryInterface, factoryReference, factoryReference, createInstance, lockServer
};

static struct Factory openFactory = { { (IClassFactoryVtbl *)&factoryFunctions }, &CLSID_FileOpenDialog, FALSE };
static struct Factory saveFactory = { { (IClassFactoryVtbl *)&factoryFunctions }, &CLSID_FileSaveDialog, TRUE };

HRESULT WINAPI DllGetClassObject(REFCLSID class, REFIID identifier, void **result)
{
    if (IsEqualCLSID(class, &CLSID_FileOpenDialog)) {
        return factoryQueryInterface(&openFactory.object, identifier, result);
    }
    if (IsEqualCLSID(class, &CLSID_FileSaveDialog)) {
        return factoryQueryInterface(&saveFactory.object, identifier, result);
    }
    return ((GetClassObject)(void *)original("DllGetClassObject"))(class, identifier, result);
}
