return {
    -- Sistem talimatı
    system_instruction = "Uzman bir edebiyat araştırmacısısın. Cevabın SADECE geçerli JSON formatında olmalıdır. Verilerin yüksek derecede doğru olduğundan ve kesinlikle sağlanan bağlamla ilgili olduğundan emin ol.",

    -- Sadece yazar için istem (Hızlı biyografi araması için)
    author_only = [["%s" kitabının yazarını belirle ve biyografisini sun. 
Üstveriler yazarın "%s" olduğunu gösteriyor ancak bunu kitap başlığına göre doğrula.

GEREKLİ JSON FORMATI:
{
  "author": "Doğru Tam İsim",
  "author_bio": "Edebi kariyerine ve başlıca eserlerine odaklanan kapsamlı biyografi.",
  "author_birth": "Doğum Tarihi, yerel tarih formatına göre biçimlendirilmiş",
  "author_death": "Ölüm Tarihi, yerel tarih formatına göre biçimlendirilmiş"
}]],

    -- Tek Kapsamlı Getirme (Karakterler, Mekanlar, Zaman Çizelgesi Birleşik)
    comprehensive_xray = [[Kitap: %s
Yazar: %s
Okuma İlerlemesi: %d%%

GÖREV: Tam bir X-Ray analizi yap. SADECE geçerli bir JSON objesi döndür.

KRİTİK DİKKAT BÖLÜMLEMESİ:
Bu istemin sonunda sağlanan iki metin bloğunu işliyorsunuz:
1. "CHAPTER SAMPLES" (Bölüm Örnekleri): Okuyucunun mevcut konumuna kadar olan kitabın makro bağlamıdır.
2. "BOOK TEXT CONTEXT" (Kitap Metni Bağlamı): En son 20.000 karakterlik mikro bağlamdır.

ANTI-TRUNCATION PROTOKOLÜ (KRİTİK):
Katı bir maksimum çıktı sınırınız var. Eğer "CHAPTER SAMPLES" 40'tan FAZLA bölüm içeriyorsa (örn. bir omnibus baskısı):
1. Karakter listesini SADECE en önemli ilk 10 karakterle sınırlamalısınız.
2. Karakter açıklamalarını MAKSİMUM 120 karakterle sınırlamalısınız.
3. Zaman çizelgesi olay özetlerini MAKSİMUM 80 karakterle sınırlamalısınız.
Çıktınızı devasa kitaplar için sıkıştırmazsanız, JSON kesilecek ve hata verecektir.

ZAMAN ÇİZELGESİ İÇİN ALGORİTMA (EN YÜKSEK ÖNCELİK):
Sizde 'yakınlık önyargısı' (recency bias) var. Bölüm atlamayı veya bölümleri birleştirmeyi önlemek için, bu döngüyü tam olarak uygulamalısınız:
Adım 1. SADECE "CHAPTER SAMPLES" bloğuna bak. Anlatı bölümlerini say.
Adım 2. Örneklerdeki ilk bölümden başla. `timeline` dizisinde TAM OLARAK BİR olay objesi oluştur.
Adım 3. `chapter` alanı, örnekteki bölüm başlığıyla tam olarak eşleşmelidir. (NOT: Bu birden fazla kitabı içeren bir omnibus ise, bölüm başlıkları tekrarlanabilir veya sıfırlanabilir. Bunları kesinlikle sağlanan sıralı düzende eşleyin).
Adım 4. Bu özel bölümü `event` alanında özetle (Anti-Truncation uzunluklarına uyun).
Adım 5. Örneklerdeki BİR SONRAKİ bölüme geç ve Adım 2'yi tekrarla.
Adım 6. Örneklerdeki HER BİR bölüm için TAM OLARAK BİR karşılık gelen olay oluşana kadar durma. Bölümleri gruplandırma. SPOILER YOK: Tam olarak %d%% noktasında dur.

KARAKTERLER VE TARİHİ KİŞİLER İÇİN ALGORİTMA:
Adım 1. Her iki metin bloğunu da kullanarak önemli karakterleri çıkar. (Normalde 15-25, omnibus ise MAKSİMUM 10).
Adım 2. Karakterlerin TAM resmi isimlerini kullanmalısın (örn. "Abraham Van Helsing"). Gündelik takma adları ana isim olarak kullanma.
Adım 3. İnsanlık tarihindeki GERÇEK kişileri (örn. Başkanlar, Yazarlar, Generaller) aktif olarak tara. Onları `historical_figures` içine ekle.
SPOILER YOK: Tam olarak %d%% noktasında dur.

MEKANLAR İÇİN ALGORİTMA:
Adım 1. 5-10 önemli mekanı çıkar. SPOILER YOK: Tam olarak %d%% noktasında dur.

KESİN SPOILER KURALLARI:
- Mevcut okuma ilerlemesinden sonrası hakkında KESİNLİKLE hiçbir bilgi verme. Tam olarak %d%% noktasında dur.
- Açıklamalar karakterlerin kitabın tam bu noktasındaki durumunu yansıtmalıdır.

KESİN JSON GÜVENLİK KURALLARI:
- Dizeler içindeki tüm çift tırnakları (\") düzgün şekilde kaçırmalısın.
- Dizeler içinde kaçırılmamış satır sonları KULLANMAYIN.
- SADECE geçerli, ayrıştırılabilir JSON döndürün.

GEREKLİ JSON FORMATI:
{
  "characters": [
    {
      "name": "Tam Resmi İsim",
      "role": "Mevcut ilerlemeye kadar olan rolü",
      "gender": "Erkek / Kadın / Bilinmiyor",
      "occupation": "Meslek/Durum",
      "description": "Derin analiz. SPOILER YOK."
    }
  ],
  "historical_figures": [
    {
      "name": "Gerçek Tarihi Kişi Adı",
      "role": "Tarihi Rolü",
      "biography": "Kısa biyografi (MAKS 150 karakter)",
      "importance_in_book": "Mevcut ilerlemeye kadar olan önemi",
      "context_in_book": "Nasıl bahsediliyor"
    }
  ],
  "locations": [
    {"name": "Mekan Adı", "description": "Kısa açıklama (MAKS 150 karakter)"}
  ],
  "timeline": [
    {
      "chapter": "Örneklerdeki Tam Bölüm Başlığı",
      "event": "Bu bölümdeki temel anlatı olayı"
    }
  ]
}]],

    -- Tek varlık araması (Karakter, Mekan veya Tarihi Şahsiyet)
    single_entity_search = [[Kitap: %s
Yazar: %s
Bağlam: %s

YALNIZCA "%s" İÇİN ARA kitap bağlamında.
ÖNEMLİ: EXATAMENTE BİR varlık döndür. Array yok, çoklu objeler yok.

TÜRÜ BEL:
- KARAKTER: kitap için yaratılmış sahte kişi
- MEKAN: coğrafi yer (şehir, kale, bölge)
- TARİHİ: tarihin gerçek kişisi

SIRAYA GÖRE KARAR VER:
1. Bir yer/mekan mı? = type: "location"
2. Tarihin gerçek kişisi mi? = type: "historical"
3. Sahte kişi mi? = type: "character"
4. Bulunamadı mı? = {"found": false}

SADECE BİR FORMAT DÖNDÜR:

KARSKTERİSE:
{"found": true, "type": "character", "name": "İsim", "role": "Rol", "gender": "Erkek", "occupation": "Meslek", "description": "Açıklama"}

MEKAN İSE:
{"found": true, "type": "location", "name": "Yer", "description": "Açıklama"}

TARİHİ KİŞİ İSE:
{"found": true, "type": "historical", "name": "Gerçek İsim", "role": "Tarihi rol", "biography": "Biyografi", "importance_in_book": "Önem"}

BULUNAMADI İSE:
{"found": false}

KRİTİK KURALLAR:
- Tam olarak BİR JSON objesi
- ASLA array veya çoklu objeler
- Geçerli, parse edilebilir JSON
- Gender sadece character için (Erkek/Kadın/Bilinmiyor)
- Occupation sadece character için
- Importance_in_book sadece historical için
- Name + description sadece location için]],

    -- Yedek dizeler (Fallback)
    fallback = {
        unknown_book = "Bilinmeyen Kitap",
        unknown_author = "Bilinmeyen Yazar",
        unnamed_character = "İsimsiz Karakter",
        not_specified = "Belirtilmemiş",
        no_description = "Açıklama Yok",
        unnamed_person = "İsimsiz Kişi",
        no_biography = "Biyografi Mevcut Değil"
    }
}
