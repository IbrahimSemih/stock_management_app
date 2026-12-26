import 'dart:convert';

class Product {
  int? id;
  String name;
  String? barcode;
  int categoryId;
  int? brandId;
  String? model;
  int stock;

  /// Bu ürüne özel düşük stok eşiği; null ise ayarlardaki genel eşik geçerlidir.
  int? minStock;
  double purchasePrice;
  double salePrice;
  String? imagePath;
  String? description;
  String createdAt;
  String updatedAt;

  /// Doluysa ürün silinmiştir; yalnızca geçmiş hareketler için tutulur.
  final String? deletedAt;

  Product({
    this.id,
    required this.name,
    this.barcode,
    required this.categoryId,
    this.brandId,
    this.model,
    required this.stock,
    this.minStock,
    required this.purchasePrice,
    required this.salePrice,
    this.imagePath,
    this.description,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;

  factory Product.fromMap(Map<String, dynamic> map) => Product(
    id: map['id'] as int?,
    name: map['name'] as String,
    barcode: map['barcode'] as String?,
    categoryId: map['category_id'] as int? ?? 0,
    brandId: map['brand_id'] as int?,
    model: map['model'] as String?,
    stock: map['stock'] as int,
    minStock: map['min_stock'] as int?,
    purchasePrice: (map['purchase_price'] as num).toDouble(),
    salePrice: (map['sale_price'] as num).toDouble(),
    imagePath: map['image_path'] as String?,
    description: map['description'] as String?,
    createdAt: map['created_at'] as String? ?? '',
    updatedAt: map['updated_at'] as String? ?? '',
    deletedAt: map['deleted_at'] as String?,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'barcode': barcode,
    'category_id': categoryId,
    'brand_id': brandId,
    'model': model,
    'stock': stock,
    'min_stock': minStock,
    'purchase_price': purchasePrice,
    'sale_price': salePrice,
    'image_path': imagePath,
    'description': description,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  String toJson() => json.encode(toMap());
}
