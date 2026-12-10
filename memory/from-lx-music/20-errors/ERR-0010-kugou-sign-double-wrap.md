# ERR-0010 —— 酷狗签名实现错误：把双侧包裹写成了单侧拼接

- 编号：ERR-0010 ｜ 类型：错误点 ｜ 日期：2026-11-11 ｜ 关联：FIND-SIGN-KUGOU-01 / T-063
- 关键词：kugou, signature, md5, 双侧包裹, 死代码

## 症状

main/src/provider/kugou/sign.mjs 原实现为 md5(canonical + secret)，且返回值表达式因 + 运算符优先级恒走 false 分支（死代码）。

## 根因

只看了一处调用点 a(c(map) + str)，没有回到被调函数 a(String) 看参数怎么用。实际实现（w.java:315-322）：

    public static String a(String str) {
        String sec = config.c.a().b(config.a.lp);
        return ba.c(sec + str + sec);   // 双侧包裹
    }
    public static String a(String str, String k) { return ba.c(k + str + k); }

## 修正

1. kugouSign(params, secret) = md5(secret + canonical + secret)；
2. 删除死代码；
3. 补 kugouSignNoEq（对应 w.a(Map,String) 的 k+v 直连变体）；
4. 用例 TC-KG-0003 增加反向断言：md5(canonical + secret) 必须不相等，防止回退。

## 教训

看到一个调用点不等于看懂函数：参数里带 str 时，必须回到被调函数看它怎么用这个参数。