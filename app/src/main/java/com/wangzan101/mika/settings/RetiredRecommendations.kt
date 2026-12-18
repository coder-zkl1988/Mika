package com.wangzan101.mika.settings

import java.security.MessageDigest
import java.util.Base64

/** Exact title + prompt fingerprints of discontinued default tasks, across locales and prior
 * app names. Leave edited suggestions untouched without shipping the old promotional copy. */
internal object RetiredRecommendations {
    fun matches(title: String, prompt: String): Boolean {
        val bytes = "$title\u0000$prompt".toByteArray()
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes).copyOf(16)
        return Base64.getEncoder().withoutPadding().encodeToString(digest) in retired
    }

    private val retired = setOf(
        "++YQDmrKCAwOW6ljoT1SXQ", "/eb1i63Btqt3i8AvDxRKnw", "0ofAEuBLT9E2Ap+aEuryhw",
        "0qC7WViQC5Bqz7Gd6FG69g", "0rkT9kA0Zy6XObj26Mc7iA", "15QDilbWCx3qlHgqRJ8QOg",
        "1CROgnP8KNrwLkYR/aFrCg", "1LZth0QbGF+x+7NLM6r6Vg", "21F5MqcWeq45qOYUn1rZHA",
        "286RARZi5awhwpSXU0gPBQ", "2B3/HXRWD43mF8w47WBatw", "3brsXuSMxpu4oSs6b2MShA",
        "3dpy3/AxvT6D6IDKUgx8tg", "48qV5pGetwsWFsYUhl4f/A", "4bRj2NpC3bzqKD9jvSr74w",
        "6TJ5w1ri4Ti5TV7vjXlTdg", "7RKC5EVQ5PMpoE7frZQ8eg", "7WY41Xfneo0zGyIvmtuztg",
        "88aYpI0ord3J9qBup8r4/A", "8bPaVDsAu3evrzogSoihJg", "8jNSfvBfEY4zLBBqHwMzAg",
        "9EQLDJhZx247TaDFN0X08g", "AUd22i7qy+PotwYGYRXiAA", "AZQUuBe9Lemy0yvJMP9AsQ",
        "B/w7KQAn2CR0O6QLpF5RIg", "BSyRrMlTlGfDYzD7V9xajA", "GPbqIcsyIstLy7cDIlzgoA",
        "Gr0z7l8RXYg2VguGPrpFAw", "H6D5lqWcGqtSLQxAQ061CQ", "HME93eN7oGYCB/XLzK8yVw",
        "HMgnPbXNENhxU8aaD5zmlQ", "IeyuGnVLnbtg8xEusbyAfw", "ImnKHVs9lfeurwjXNDpb/A",
        "K0YNFRSKZHei9Qxv2YS+ug", "MPr6ok3GrFBCOK6GDlzuzw", "MlgMBJTsI6JXDq4W2yrtbA",
        "NHSxGZ4GIygf4kp/MeNcEw", "OybQm9U4hokAASTPl9q26A", "Q8aiQIXAfat9zVdHt3Gaew",
        "QkhPV8Bh4/c9igiF2TrOLQ", "Qz29ODiC2xn0v8GPMtHP/g", "RIzNSIa8k8xmAtJDv/tKSg",
        "RatobQ/t00YZKYs3n4kopw", "Rup+n4l8kOXm287+xVRElQ", "SPAyVASyKddOgj54dAmWIw",
        "Sgr6TgXdc06XOejutVqEiw", "SxWe3YkOeSB7kWMWyJRw/A", "TFPZLRL9SKPyVeGN+Gw8Mg",
        "TKGoj/xfj95SR+6jDF2n6w", "Tay2PEQNxwgInzcgKuvjFw", "U2xjfJH6p9H26AAuCEYVEQ",
        "UM6CGxLhZz/9AySkVrsxyA", "UbjFC4YncV59YxRZDYPiZA", "UzMBkakzli2h8/98C7ZKIQ",
        "V1/SpNj7X6SqE6yOT1mY0g", "VS3oaPPM/aOBUy9iKzRiVQ", "VpyM4GenQUIxJrPK2Z6HqQ",
        "Vqqe4iuqjJQV0lT88ddv8w", "WVBvd7eIDS4N7EecXq4iEQ", "X0heojDpUtUQ3N0Lkz2iFg",
        "XYv6bz2ZnVz7qAHcRhHxFw", "Xw//Z0cgNXRaXDUFcFGHEQ", "YFP4gUpfwRo5dI6y9TxsEQ",
        "a88Tumt8/234/FkQ//pyOw", "awLxLK/+FmG7bRuuwfBNSg", "azMRyHTU/oS8uuNApCMQ4A",
        "b+s5OWLNHRQ04id0Wt+H0Q", "bC9NU8R/dA1tXTGZmNyRNQ", "cEsyLkdbAaK02o7nZ0FlKw",
        "caIEYMiIbyrFlSXzfdBK+g", "cldSlQUMyFHBhifwpuafZQ", "dSm4UXN2DG1/OWR46t0wTg",
        "dZ7UNWaNU+Owq2YI2iPlWg", "dvboj4zWTo/gp51htQobMw", "etc4h29Rk/OdPLU71CxDrQ",
        "fJy0hH9toAt1jCHoNkfXJQ", "ff5LJQcmvuf2KuhMLQKQEg", "g+owjimTD55ii4v/SHna7A",
        "gCMxQ2mApVWLhxlNx9Gl0g", "gFLOmfHu83efovb3lR/+WQ", "gPxyknVkQCm81MHM+GQk7g",
        "gpNXjfd3oFqcakzY9/ICzA", "h7KNcn0DE7xs8qzar4ujiQ", "hAXF+1Jcd5pjmN9691XTvA",
        "hjXeoApIvpEeYYqOxJHB4g", "iFMTeZgLv+JsdqDRi7GtaA", "ie+5rNpjfvy1ShvPPb+BRQ",
        "ipHX96Vltlmd/pYRazndLQ", "lOXFwIIKhqnA/KSfSMnqxQ", "m7eg5KT50wEnp3ghB82+tQ",
        "n0QI/sEr2+KvMBhYkWUsvw", "nfZNoDfy7skJUojNApc/1Q", "ngBzENhGqkfNJhneOZqLrQ",
        "nmuLebjiXmivATSKsM4pHQ", "oE0uqcCB3mK8uyobOF+Vhw", "ojwRswkjHnH2mkrtUQd++A",
        "owmDe9FNHJ8d970VW2/EKw", "pWPm5uOkYtSxPiCZ0tqgMg", "pxf39gN3K+DGqCz0qUfhDw",
        "qn1uEGygZZCKTZJJ0bguAQ", "rGcT/xu6to3rFZRki8rVNA", "tQ/shwqb35Dh7fPP2vmh4w",
        "tY6yefwf/gl6hsk+3IPYaA", "tvLm9sjjxoJ0Whl2D0Yt2A", "tyTCNZoLSTTpqk02DnM3+A",
        "uWc/68wA3+MgKenFbCPB6A", "udy5H090obRXaaKJvr6rmw", "un0C2FkhZUCaAX0F+h+BGg",
        "wDn3vRznYbyh3QdVOjKzRg", "wvANE9nuWP+y9laVdso4pQ", "x6Z3knUVKVoqOEAVDzpCSA",
        "yx3DGNh/0GcpQ096qYDTPA", "zzr3uF/4mzbVDcKmzGupnw",
    )
}
