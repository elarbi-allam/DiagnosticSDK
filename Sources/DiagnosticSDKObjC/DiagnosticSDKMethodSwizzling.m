#import "DiagnosticSDKMethodSwizzling.h"
#import <objc/runtime.h>
#import <mach-o/dyld.h>

@implementation DiagnosticSDKMethodSwizzling

+ (void)swizzleClassMethod:(SEL)originalSelector withMethod:(SEL)swizzledSelector forClass:(Class)cls {
    // 1. Get the metaclass, because we are swizzling class methods (+), not instance methods (-)
    Class metaClass = object_getClass((id)cls);
    
    Method originalMethod = class_getClassMethod(cls, originalSelector);
    Method swizzledMethod = class_getClassMethod(cls, swizzledSelector);
    
    if (!originalMethod || !swizzledMethod) {
        return;
    }
    
    // 2. Safely attempt to add the method in case it is inherited from a superclass
    BOOL didAddMethod = class_addMethod(metaClass,
                                        originalSelector,
                                        method_getImplementation(swizzledMethod),
                                        method_getTypeEncoding(swizzledMethod));
    
    if (didAddMethod) {
        class_replaceMethod(metaClass,
                            swizzledSelector,
                            method_getImplementation(originalMethod),
                            method_getTypeEncoding(originalMethod));
    } else {
        // 3. If the method already exists, swap their implementations
        method_exchangeImplementations(originalMethod, swizzledMethod);
    }
}

+ (BOOL)replaceInstanceMethod:(SEL)selector
                      ofClass:(Class)cls
             withBlockFactory:(DiagnosticSDKImplementationBlockFactory)blockFactory {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) {
        return NO;
    }

    IMP originalImplementation = method_getImplementation(method);
    IMP replacementImplementation = imp_implementationWithBlock(blockFactory(originalImplementation));

    if (!class_addMethod(cls, selector, replacementImplementation, method_getTypeEncoding(method))) {
        method_setImplementation(method, replacementImplementation);
    }
    return YES;
}

+ (BOOL)replaceClassMethod:(SEL)selector
                   ofClass:(Class)cls
          withBlockFactory:(DiagnosticSDKImplementationBlockFactory)blockFactory {
    return [self replaceInstanceMethod:selector ofClass:object_getClass(cls) withBlockFactory:blockFactory];
}

+ (NSArray<Class> *)classesInheritingFromClass:(Class)baseClass {
    static NSData *enumeratedClassList;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        enumeratedClassList = [self enumeratedClassListWithoutRealizingClasses];
    });

    NSArray<Class> *inheritingClasses = [self classesInheritingFromClass:baseClass
                                                            amongClasses:(const Class *)enumeratedClassList.bytes
                                                                   count:enumeratedClassList.length / sizeof(Class)];
    if ([inheritingClasses containsObject:baseClass]) {
        return inheritingClasses;
    }
    return [self classesInheritingFromClassInCopiedClassList:baseClass];
}

+ (NSData *)enumeratedClassListWithoutRealizingClasses {
    if (@available(iOS 16.0, *)) {
        NSMutableData *classList = [NSMutableData data];
        void (^appendClass)(Class, BOOL *) = ^(Class enumeratedClass, BOOL *stop) {
            [classList appendBytes:&enumeratedClass length:sizeof(Class)];
        };
        uint32_t imageCount = _dyld_image_count();
        for (uint32_t imageIndex = 0; imageIndex < imageCount; imageIndex++) {
            objc_enumerateClasses(_dyld_get_image_header(imageIndex), NULL, nil, nil, appendClass);
        }
        objc_enumerateClasses(OBJC_DYNAMIC_CLASSES, NULL, nil, nil, appendClass);
        return classList;
    }
    return [NSData data];
}

+ (NSArray<Class> *)classesInheritingFromClassInCopiedClassList:(Class)baseClass {
    unsigned int loadedClassCount = 0;
    Class *loadedClasses = objc_copyClassList(&loadedClassCount);
    NSArray<Class> *inheritingClasses = [self classesInheritingFromClass:baseClass amongClasses:loadedClasses count:loadedClassCount];
    free(loadedClasses);
    return inheritingClasses;
}

+ (NSArray<Class> *)classesInheritingFromClass:(Class)baseClass amongClasses:(const Class *)classes count:(NSUInteger)classCount {
    NSMutableArray<Class> *inheritingClasses = [NSMutableArray array];
    for (NSUInteger classIndex = 0; classIndex < classCount; classIndex++) {
        if ([self isClass:classes[classIndex] inheritingFromClass:baseClass]) {
            [inheritingClasses addObject:classes[classIndex]];
        }
    }
    return inheritingClasses;
}

+ (BOOL)doesClass:(Class)cls declareInstanceMethod:(SEL)selector {
    unsigned int methodCount = 0;
    Method *methodList = class_copyMethodList(cls, &methodCount);
    BOOL isDeclared = NO;

    for (unsigned int methodIndex = 0; methodIndex < methodCount && !isDeclared; methodIndex++) {
        isDeclared = sel_isEqual(method_getName(methodList[methodIndex]), selector);
    }

    free(methodList);
    return isDeclared;
}

+ (BOOL)isClass:(Class)candidateClass inheritingFromClass:(Class)baseClass {
    for (Class currentClass = candidateClass; currentClass; currentClass = class_getSuperclass(currentClass)) {
        if (currentClass == baseClass) {
            return YES;
        }
    }
    return NO;
}

@end
