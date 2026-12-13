# WebConfig.java 변경 (1주차)

`excludePathPatterns` 끝에 `"/health"` 추가. `/` 없이 `"health"`로 쓰면 매칭되지 않아 401.

```java
        "/v3/api-docs/**",
        "/health"
);
```
