/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "vm.h"

/* Places in the function table (Java Native Interface Specification,
   chapter 4); the numbers have been the same since Java 1.4. */
enum
{
  DefineClass = 5, FindClass = 6, Throw = 13, ExceptionOccurred = 15, ExceptionDescribe = 16,
  ExceptionClear = 17, PushLocalFrame = 19, PopLocalFrame = 20, NewGlobalRef = 21,
  DeleteGlobalRef = 22, DeleteLocalRef = 23, IsSameObject = 24, AllocObject = 27, NewObjectA = 30,
  GetObjectClass = 31, IsInstanceOf = 32, GetMethodID = 33, CallObjectMethodA = 36,
  CallBooleanMethodA = 39, CallCharMethodA = 45, CallIntMethodA = 51, CallLongMethodA = 54,
  CallVoidMethodA = 63, GetFieldID = 94, GetObjectField = 95, GetLongField = 101,
  SetLongField = 110, GetStaticMethodID = 113, CallStaticObjectMethodA = 116,
  CallStaticVoidMethodA = 143, NewString = 163, GetStringLength = 164, GetArrayLength = 171,
  NewObjectArray = 172, GetObjectArrayElement = 173, SetObjectArrayElement = 174, RegisterNatives = 215,
  GetStringRegion = 220
};
/* The same for the invocation interface (chapter 5). */
enum { GetEnv = 6, AttachCurrentThreadAsDaemon = 7 };

#define VERSION_1_8 0x00010008
#define CLASS_FILE_1_8 52

#define CALL(env, place, result, ...) ((result (*)(JavaEnv, ##__VA_ARGS__))(*(env))[place])

static void ***gVM;

int vm_open(const char *path)
{
  void *library = dlopen(path, RTLD_NOW | RTLD_NOLOAD);
  int32_t (*created)(void ****, int32_t, int32_t *);
  int32_t count = 0;
  *(void **)&created = library ? dlsym(library, "JNI_GetCreatedJavaVMs") : NULL;
  if (created == NULL || created(&gVM, 1, &count) != 0 || count != 1)
    {
      fprintf(stderr, "java-appmenu-do: no virtual machine in %s\n", path);
      return 0;
    }
  return 1;
}

JavaEnv vm_env(void)
{
  struct { int32_t version; const char *name; JavaRef group; } thread = { VERSION_1_8, "gad-appmenu", NULL };
  JavaEnv env = NULL;
  if (((int32_t (*)(void ***, JavaEnv *, int32_t))(*gVM)[GetEnv])(gVM, &env, VERSION_1_8) != 0
      && ((int32_t (*)(void ***, JavaEnv *, void *))(*gVM)[AttachCurrentThreadAsDaemon])(gVM, &env, &thread) != 0)
    {
      return NULL;
    }
  return env;
}

#pragma mark Task class

typedef struct
{
  unsigned char bytes[512];
  size_t length;
} ClassFile;

static void put(ClassFile *file, unsigned value, int size)
{
  while (size-- > 0)
    {
      file->bytes[file->length++] = (unsigned char)(value >> (8 * size));
    }
}

static void put_text(ClassFile *file, const char *text)
{
  size_t length = strlen(text);
  put(file, 1, 1);
  put(file, (unsigned)length, 2);
  memcpy(file->bytes + file->length, text, length);
  file->length += length;
}

/* Only an object of a class can be put into the event queue, and no class of
   Java itself calls C.  This is
     final class AppMenuTask implements Runnable
     { long fn, data; public native void run(); }
   in the format of chapter 4 of the Java Virtual Machine Specification.  There
   is no Java code in it, so nothing depends on a compiler. */
JavaRef vm_task_class(JavaEnv env, void (*run)(JavaEnv env, JavaRef self))
{
  static const char *const names[] = { "io/github/gershwin_desktop/AppMenuTask", "java/lang/Object",
                                       "java/lang/Runnable" };
  static const char *const texts[] = { "fn", "J", "data", "run", "()V" };
  enum { This = 2, Super = 4, Interface = 6, Fn, Long, Data, Run, NoArguments, Constants };
  enum { Public = 0x0001, Final = 0x0010, SuperFlag = 0x0020, Native = 0x0100 };
  struct { const char *name; const char *signature; void *function; } native
      = { "run", "()V", (void *)run };
  ClassFile file = { .length = 0 };
  JavaRef local, cls;

  put(&file, 0xcafebabe, 4);
  put(&file, CLASS_FILE_1_8, 4);
  put(&file, Constants, 2);
  for (int i = 0; i < 3; i++)
    {
      put_text(&file, names[i]);
      put(&file, 7, 1); /* a class, named by the text before it */
      put(&file, (unsigned)(2 * i + 1), 2);
    }
  for (int i = 0; i < 5; i++)
    {
      put_text(&file, texts[i]);
    }
  put(&file, Final | SuperFlag, 2);
  put(&file, This, 2);
  put(&file, Super, 2);
  put(&file, 1, 2);
  put(&file, Interface, 2);
  put(&file, 2, 2);
  for (int name = Fn; name <= Data; name += Data - Fn)
    {
      put(&file, 0, 2);
      put(&file, (unsigned)name, 2);
      put(&file, Long, 2);
      put(&file, 0, 2);
    }
  put(&file, 1, 2);
  put(&file, Public | Native, 2);
  put(&file, Run, 2);
  put(&file, NoArguments, 2);
  put(&file, 0, 2);
  put(&file, 0, 2);

  local = CALL(env, DefineClass, JavaRef, const char *, JavaRef, const void *, int32_t)(
      env, names[0], NULL, file.bytes, (int32_t)file.length);
  if (local == NULL
      || CALL(env, RegisterNatives, int32_t, JavaRef, const void *, int32_t)(env, local, &native, 1) != 0)
    {
      return NULL;
    }
  cls = vm_retain(env, local);
  vm_forget(env, local);
  return cls;
}

/* The same for
     final class <name> implements <interface> { public native void <method>; }
   which Java calls with the events it reports to a listener. */
JavaRef vm_listener_class(JavaEnv env, const char *name, const char *interface, const char *method,
                          const char *signature, void (*fn)(JavaEnv env, JavaRef self, JavaRef argument))
{
  enum { This = 2, Super = 4, Interface = 6, Method, Signature, Constants };
  enum { Public = 0x0001, Final = 0x0010, SuperFlag = 0x0020, Native = 0x0100 };
  const char *const names[] = { name, "java/lang/Object", interface };
  struct { const char *name; const char *signature; void *function; } native = { method, signature, (void *)fn };
  ClassFile file = { .length = 0 };
  JavaRef local, cls;

  if (strlen(name) + strlen(interface) + strlen(method) + strlen(signature) > sizeof file.bytes - 128)
    {
      return NULL;
    }
  put(&file, 0xcafebabe, 4);
  put(&file, CLASS_FILE_1_8, 4);
  put(&file, Constants, 2);
  for (int i = 0; i < 3; i++)
    {
      put_text(&file, names[i]);
      put(&file, 7, 1);
      put(&file, (unsigned)(2 * i + 1), 2);
    }
  put_text(&file, method);
  put_text(&file, signature);
  put(&file, Final | SuperFlag, 2);
  put(&file, This, 2);
  put(&file, Super, 2);
  put(&file, 1, 2);
  put(&file, Interface, 2);
  put(&file, 0, 2); /* no fields */
  put(&file, 1, 2);
  put(&file, Public | Native, 2);
  put(&file, Method, 2);
  put(&file, Signature, 2);
  put(&file, 0, 2);
  put(&file, 0, 2);

  local = CALL(env, DefineClass, JavaRef, const char *, JavaRef, const void *, int32_t)(
      env, name, NULL, file.bytes, (int32_t)file.length);
  if (local == NULL
      || CALL(env, RegisterNatives, int32_t, JavaRef, const void *, int32_t)(env, local, &native, 1) != 0)
    {
      return NULL;
    }
  cls = vm_retain(env, local);
  vm_forget(env, local);
  return cls;
}

#pragma mark Calls

JavaRef vm_class(JavaEnv env, const char *name)
{
  JavaRef local = CALL(env, FindClass, JavaRef, const char *)(env, name);
  JavaRef cls = local ? vm_retain(env, local) : NULL;
  vm_forget(env, local);
  return cls;
}

JavaMember vm_method(JavaEnv env, JavaRef cls, const char *name, const char *signature)
{
  return CALL(env, GetMethodID, JavaMember, JavaRef, const char *, const char *)(env, cls, name, signature);
}

JavaMember vm_static_method(JavaEnv env, JavaRef cls, const char *name, const char *signature)
{
  return CALL(env, GetStaticMethodID, JavaMember, JavaRef, const char *, const char *)(env, cls, name, signature);
}

JavaMember vm_field(JavaEnv env, JavaRef cls, const char *name, const char *signature)
{
  return CALL(env, GetFieldID, JavaMember, JavaRef, const char *, const char *)(env, cls, name, signature);
}

int vm_push(JavaEnv env, int references)
{
  return CALL(env, PushLocalFrame, int32_t, int32_t)(env, references) == 0;
}

JavaRef vm_pop(JavaEnv env, JavaRef result)
{
  return CALL(env, PopLocalFrame, JavaRef, JavaRef)(env, result);
}

JavaRef vm_retain(JavaEnv env, JavaRef object)
{
  return CALL(env, NewGlobalRef, JavaRef, JavaRef)(env, object);
}

void vm_release(JavaEnv env, JavaRef object)
{
  CALL(env, DeleteGlobalRef, void, JavaRef)(env, object);
}

void vm_forget(JavaEnv env, JavaRef object)
{
  CALL(env, DeleteLocalRef, void, JavaRef)(env, object);
}

int vm_same(JavaEnv env, JavaRef a, JavaRef b)
{
  return CALL(env, IsSameObject, uint8_t, JavaRef, JavaRef)(env, a, b);
}

JavaRef vm_class_of(JavaEnv env, JavaRef object)
{
  return CALL(env, GetObjectClass, JavaRef, JavaRef)(env, object);
}

int vm_is_a(JavaEnv env, JavaRef object, JavaRef cls)
{
  return object != NULL && CALL(env, IsInstanceOf, uint8_t, JavaRef, JavaRef)(env, object, cls);
}

JavaRef vm_thrown(JavaEnv env)
{
  JavaRef exception = CALL(env, ExceptionOccurred, JavaRef)(env);
  if (exception != NULL)
    {
      CALL(env, ExceptionClear, void)(env);
    }
  return exception;
}

void vm_throw(JavaEnv env, JavaRef exception)
{
  CALL(env, Throw, int32_t, JavaRef)(env, exception);
}

int vm_failed(JavaEnv env)
{
  JavaRef exception = CALL(env, ExceptionOccurred, JavaRef)(env);
  if (exception == NULL)
    {
      return 0;
    }
  CALL(env, ExceptionDescribe, void)(env);
  CALL(env, ExceptionClear, void)(env);
  vm_forget(env, exception);
  return 1;
}

JavaRef vm_new(JavaEnv env, JavaRef cls, JavaMember constructor, const JavaValue *arguments)
{
  return CALL(env, NewObjectA, JavaRef, JavaRef, JavaMember, const JavaValue *)(env, cls, constructor, arguments);
}

JavaRef vm_alloc(JavaEnv env, JavaRef cls)
{
  return CALL(env, AllocObject, JavaRef, JavaRef)(env, cls);
}

#define METHOD_CALL(name, place, result, java_result) \
  result name(JavaEnv env, JavaRef object, JavaMember method, const JavaValue *arguments) \
  { \
    return CALL(env, place, java_result, JavaRef, JavaMember, const JavaValue *)(env, object, method, arguments); \
  }
METHOD_CALL(vm_object, CallObjectMethodA, JavaRef, JavaRef)
METHOD_CALL(vm_bool, CallBooleanMethodA, int, uint8_t)
METHOD_CALL(vm_int, CallIntMethodA, int, int32_t)
METHOD_CALL(vm_char, CallCharMethodA, int, uint16_t)
METHOD_CALL(vm_long, CallLongMethodA, int64_t, int64_t)
METHOD_CALL(vm_void, CallVoidMethodA, void, void)
METHOD_CALL(vm_static_object, CallStaticObjectMethodA, JavaRef, JavaRef)
METHOD_CALL(vm_static_void, CallStaticVoidMethodA, void, void)

JavaRef vm_get_object(JavaEnv env, JavaRef object, JavaMember field)
{
  return CALL(env, GetObjectField, JavaRef, JavaRef, JavaMember)(env, object, field);
}

int64_t vm_get_long(JavaEnv env, JavaRef object, JavaMember field)
{
  return CALL(env, GetLongField, int64_t, JavaRef, JavaMember)(env, object, field);
}

void vm_set_long(JavaEnv env, JavaRef object, JavaMember field, int64_t value)
{
  CALL(env, SetLongField, void, JavaRef, JavaMember, int64_t)(env, object, field, value);
}

int vm_count(JavaEnv env, JavaRef array)
{
  return array ? CALL(env, GetArrayLength, int32_t, JavaRef)(env, array) : 0;
}

JavaRef vm_element(JavaEnv env, JavaRef array, int index)
{
  return CALL(env, GetObjectArrayElement, JavaRef, JavaRef, int32_t)(env, array, index);
}

JavaRef vm_new_array(JavaEnv env, JavaRef cls, int count)
{
  return CALL(env, NewObjectArray, JavaRef, int32_t, JavaRef, JavaRef)(env, count, cls, NULL);
}

void vm_set_element(JavaEnv env, JavaRef array, int index, JavaRef value)
{
  CALL(env, SetObjectArrayElement, void, JavaRef, int32_t, JavaRef)(env, array, index, value);
}

JavaRef vm_string(JavaEnv env, const uint16_t *characters, size_t length)
{
  return CALL(env, NewString, JavaRef, const uint16_t *, int32_t)(env, characters, (int32_t)length);
}

uint16_t *vm_characters(JavaEnv env, JavaRef string, size_t *length)
{
  int32_t count;
  uint16_t *characters;
  if (string == NULL)
    {
      return NULL;
    }
  count = CALL(env, GetStringLength, int32_t, JavaRef)(env, string);
  characters = malloc(sizeof *characters * ((size_t)count + 1));
  if (characters == NULL)
    {
      return NULL;
    }
  CALL(env, GetStringRegion, void, JavaRef, int32_t, int32_t, uint16_t *)(env, string, 0, count, characters);
  *length = (size_t)count;
  return characters;
}
