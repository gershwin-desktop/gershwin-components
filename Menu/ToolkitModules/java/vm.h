/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The few functions of the Java Native Interface that java.c needs, called by
 * their place in the table that the published interface fixes for every Java
 * version.  No JDK is needed to build. */

#ifndef GAD_VM_H
#define GAD_VM_H

#include <stddef.h>
#include <stdint.h>

typedef void *JavaRef;     /* an object or a class */
typedef void *JavaMember;  /* a method or a field */
typedef void ***JavaEnv;   /* per thread, points to the function table */

typedef union
{
  uint8_t z;
  int32_t i;
  int64_t j;
  JavaRef l;
} JavaValue;

/* Opens the virtual machine in the library at path; returns 0 with a message
   if it runs none. */
int vm_open(const char *path);
/* The environment of the calling thread, which becomes a daemon thread of the
   virtual machine if it is none yet.  NULL when Java is shutting down. */
JavaEnv vm_env(void);

/* Defines a class with the fields "long fn" and "long data" that implements
   Runnable with run, a native method.  Returns a global reference. */
JavaRef vm_task_class(JavaEnv env, void (*run)(JavaEnv env, JavaRef self));

/* Defines a class without fields that implements interface with method, a
   native method that takes one object and returns nothing.  Returns a global
   reference. */
JavaRef vm_listener_class(JavaEnv env, const char *name, const char *interface, const char *method,
                          const char *signature, void (*fn)(JavaEnv env, JavaRef self, JavaRef argument));

JavaRef vm_class(JavaEnv env, const char *name); /* a global reference */
JavaMember vm_method(JavaEnv env, JavaRef cls, const char *name, const char *signature);
JavaMember vm_static_method(JavaEnv env, JavaRef cls, const char *name, const char *signature);
JavaMember vm_field(JavaEnv env, JavaRef cls, const char *name, const char *signature);

/* Exactly one of these per frame of local references. */
int vm_push(JavaEnv env, int references);
JavaRef vm_pop(JavaEnv env, JavaRef result);

JavaRef vm_retain(JavaEnv env, JavaRef object); /* a global reference */
void vm_release(JavaEnv env, JavaRef object);
void vm_forget(JavaEnv env, JavaRef object);    /* drops a local reference */
int vm_same(JavaEnv env, JavaRef a, JavaRef b);
JavaRef vm_class_of(JavaEnv env, JavaRef object);
int vm_is_a(JavaEnv env, JavaRef object, JavaRef cls); /* 0 for NULL */

/* Takes the pending exception, a local reference; NULL if there is none.  Calls
   that threw return 0 or NULL. */
JavaRef vm_thrown(JavaEnv env);
void vm_throw(JavaEnv env, JavaRef exception);
/* Prints and forgets an exception; returns whether there was one. */
int vm_failed(JavaEnv env);

JavaRef vm_new(JavaEnv env, JavaRef cls, JavaMember constructor, const JavaValue *arguments);
JavaRef vm_alloc(JavaEnv env, JavaRef cls); /* without a constructor */
JavaRef vm_object(JavaEnv env, JavaRef object, JavaMember method, const JavaValue *arguments);
int vm_bool(JavaEnv env, JavaRef object, JavaMember method, const JavaValue *arguments);
int vm_int(JavaEnv env, JavaRef object, JavaMember method, const JavaValue *arguments);
int vm_char(JavaEnv env, JavaRef object, JavaMember method, const JavaValue *arguments);
int64_t vm_long(JavaEnv env, JavaRef object, JavaMember method, const JavaValue *arguments);
void vm_void(JavaEnv env, JavaRef object, JavaMember method, const JavaValue *arguments);
JavaRef vm_static_object(JavaEnv env, JavaRef cls, JavaMember method, const JavaValue *arguments);
void vm_static_void(JavaEnv env, JavaRef cls, JavaMember method, const JavaValue *arguments);

JavaRef vm_get_object(JavaEnv env, JavaRef object, JavaMember field);
int64_t vm_get_long(JavaEnv env, JavaRef object, JavaMember field);
void vm_set_long(JavaEnv env, JavaRef object, JavaMember field, int64_t value);

int vm_count(JavaEnv env, JavaRef array); /* 0 for NULL */
JavaRef vm_element(JavaEnv env, JavaRef array, int index);
JavaRef vm_new_array(JavaEnv env, JavaRef cls, int count); /* of objects, all NULL */
void vm_set_element(JavaEnv env, JavaRef array, int index, JavaRef value);
JavaRef vm_string(JavaEnv env, const uint16_t *characters, size_t length);
/* The UTF-16 characters of a string, to be freed; NULL for NULL. */
uint16_t *vm_characters(JavaEnv env, JavaRef string, size_t *length);

#endif
