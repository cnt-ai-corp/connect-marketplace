export interface DemoCategory {
  slug: string
  name: string
  description: string
  photo: string
}

export interface DemoProduct {
  slug: string
  name: string
  category: string
  priceRub: number
  description: string
  colors: { name: string; code: string }[]
  sizes: string[]
  photos: string[]
  unavailableSize?: string
}

export const photoPositions: Record<string, string> = {
  'leather-rail': 'center 40%',
  'check-suit': 'center 35%',
  blazers: 'center 25%',
  'hoodie-street': '45% center',
  'hoodie-blue': '3% center',
  fleece: '74% center',
}

const LETTER_SIZES = ['S', 'M', 'L', 'XL', '2XL']
const SUIT_SIZES = ['46', '48', '50', '52', '54', '56']

export const demoCategories: DemoCategory[] = [
  { slug: 'jackets', name: 'Куртки', description: 'Кожа, деним, пух и флис.', photo: 'puffer' },
  {
    slug: 'suits',
    name: 'Костюмы и пиджаки',
    description: 'Костюмы и пиджаки на каждый день и на важные случаи.',
    photo: 'blue-suit',
  },
  {
    slug: 'shirts',
    name: 'Рубашки',
    description: 'Офисные и повседневные рубашки.',
    photo: 'shirt-office',
  },
  {
    slug: 'knit',
    name: 'Трикотаж и толстовки',
    description: 'Свитеры, джемперы и худи.',
    photo: 'hoodie-grey',
  },
  {
    slug: 'tshirts',
    name: 'Футболки',
    description: 'Базовые футболки из плотного хлопка.',
    photo: 'white-tee',
  },
]

export const demoProducts: DemoProduct[] = [
  {
    slug: 'kozhanaya-kurtka-rail',
    name: 'Кожаная куртка «Рейл»',
    category: 'jackets',
    priceRub: 24999,
    description: 'Куртка из мягкой кожи с отстёгивающейся подкладкой. Прямой крой и узкие рукава.',
    colors: [{ name: 'Чёрный', code: '#111111' }],
    sizes: LETTER_SIZES,
    photos: ['leather-rail', 'leather-man'],
    unavailableSize: 'XL',
  },
  {
    slug: 'kozhanaya-kurtka-man',
    name: 'Кожаная куртка «Мэн»',
    category: 'jackets',
    priceRub: 21999,
    description: 'Укороченная модель с воротником-стойкой. Подходит к джинсам и брюкам.',
    colors: [{ name: 'Чёрный', code: '#111111' }],
    sizes: LETTER_SIZES,
    photos: ['leather-man'],
  },
  {
    slug: 'puhovik-korotkiy',
    name: 'Пуховик короткий',
    category: 'jackets',
    priceRub: 17999,
    description: 'Лёгкий пуховик с ветрозащитной тканью и стёганой отделкой.',
    colors: [
      { name: 'Чёрный', code: '#111111' },
      { name: 'Оливковый', code: '#5b6446' },
    ],
    sizes: LETTER_SIZES,
    photos: ['puffer'],
    unavailableSize: 'S',
  },
  {
    slug: 'dzhinsovaya-kurtka',
    name: 'Джинсовая куртка',
    category: 'jackets',
    priceRub: 6999,
    description: 'Классическая джинсовка с двумя нагрудными карманами.',
    colors: [{ name: 'Синий', code: '#2b4a7a' }],
    sizes: LETTER_SIZES,
    photos: ['denim-jacket'],
  },
  {
    slug: 'flis-kurtka-zip',
    name: 'Флисовая куртка на молнии',
    category: 'jackets',
    priceRub: 5499,
    description: 'Тёплый флис для города и дороги. Молния во всю длину.',
    colors: [
      { name: 'Серый', code: '#8a8a85' },
      { name: 'Чёрный', code: '#111111' },
    ],
    sizes: LETTER_SIZES,
    photos: ['fleece'],
  },
  {
    slug: 'kostyum-siniy-dvoyka',
    name: 'Костюм синий двойка',
    category: 'suits',
    priceRub: 19999,
    description: 'Костюм из шерстяной ткани. Пиджак приталенного силуэта и прямые брюки.',
    colors: [{ name: 'Синий', code: '#1f2f4d' }],
    sizes: SUIT_SIZES,
    photos: ['blue-suit'],
  },
  {
    slug: 'kostyum-belyy-letniy',
    name: 'Костюм белый летний',
    category: 'suits',
    priceRub: 16999,
    description: 'Лёгкий костюм из хлопка и льна для тёплого сезона.',
    colors: [{ name: 'Белый', code: '#f5f5f2' }],
    sizes: SUIT_SIZES,
    photos: ['white-suit'],
    unavailableSize: '46',
  },
  {
    slug: 'kostyum-v-kletku',
    name: 'Костюм в клетку',
    category: 'suits',
    priceRub: 18499,
    description: 'Костюм с мелкой клеткой. Пиджак на одной пуговице.',
    colors: [{ name: 'Серый', code: '#6e6f6b' }],
    sizes: SUIT_SIZES,
    photos: ['check-suit'],
  },
  {
    slug: 'pidzhak-prilegayushchiy',
    name: 'Пиджак приталенный',
    category: 'suits',
    priceRub: 12999,
    description: 'Однобортный пиджак с подкладкой и двумя шлицами сзади.',
    colors: [
      { name: 'Чёрный', code: '#111111' },
      { name: 'Бежевый', code: '#c8b89a' },
    ],
    sizes: SUIT_SIZES,
    photos: ['blazers'],
  },
  {
    slug: 'kostyum-klassika',
    name: 'Костюм классический',
    category: 'suits',
    priceRub: 15999,
    description: 'Тёмно-синий костюм для офиса и торжеств.',
    colors: [{ name: 'Тёмно-синий', code: '#1b2538' }],
    sizes: SUIT_SIZES,
    photos: ['blue-suit'],
  },
  {
    slug: 'rubashka-ofisnaya',
    name: 'Рубашка офисная',
    category: 'shirts',
    priceRub: 3999,
    description: 'Рубашка из хлопка с классическим воротником.',
    colors: [
      { name: 'Белый', code: '#ffffff' },
      { name: 'Голубой', code: '#b9d3e6' },
    ],
    sizes: LETTER_SIZES,
    photos: ['shirt-office', 'buttons'],
  },
  {
    slug: 'rubashka-na-puguvicah',
    name: 'Рубашка на пуговицах',
    category: 'shirts',
    priceRub: 2999,
    description: 'Базовая рубашка с нагрудным карманом и застёжкой на пуговицы.',
    colors: [{ name: 'Белый', code: '#ffffff' }],
    sizes: LETTER_SIZES,
    photos: ['buttons'],
  },
  {
    slug: 'rubashka-v-polosku',
    name: 'Рубашка в полоску',
    category: 'shirts',
    priceRub: 3499,
    description: 'Рубашка с тонкой полоской для повседневных образов.',
    colors: [{ name: 'Синий', code: '#2b4a7a' }],
    sizes: LETTER_SIZES,
    photos: ['striped'],
  },
  {
    slug: 'sviter-krupnaya-vyazka',
    name: 'Свитер крупной вязки',
    category: 'knit',
    priceRub: 6499,
    description: 'Свитер из мягкой пряжи с объёмной вязкой.',
    colors: [{ name: 'Серый', code: '#9a9a94' }],
    sizes: LETTER_SIZES,
    photos: ['knits'],
  },
  {
    slug: 'hudi-siniy',
    name: 'Худи синее',
    category: 'knit',
    priceRub: 4499,
    description: 'Худи с капюшоном и флисовой изнанкой.',
    colors: [{ name: 'Синий', code: '#2b4a7a' }],
    sizes: LETTER_SIZES,
    photos: ['hoodie-blue'],
  },
  {
    slug: 'hudi-seroe',
    name: 'Худи серое',
    category: 'knit',
    priceRub: 4299,
    description: 'Плотное худи с карманом-кенгуру.',
    colors: [
      { name: 'Серый', code: '#8a8a85' },
      { name: 'Чёрный', code: '#111111' },
    ],
    sizes: LETTER_SIZES,
    photos: ['hoodie-grey'],
  },
  {
    slug: 'hudi-ulichnoe',
    name: 'Худи уличное',
    category: 'knit',
    priceRub: 4999,
    description: 'Свободный крой и широкий капюшон.',
    colors: [{ name: 'Чёрный', code: '#111111' }],
    sizes: LETTER_SIZES,
    photos: ['hoodie-street'],
    unavailableSize: '2XL',
  },
  {
    slug: 'dzhemper-tonkiy',
    name: 'Джемпер тонкий',
    category: 'knit',
    priceRub: 3999,
    description: 'Тонкий джемпер из хлопка на каждый день.',
    colors: [
      { name: 'Бежевый', code: '#c8b89a' },
      { name: 'Серый', code: '#9a9a94' },
    ],
    sizes: LETTER_SIZES,
    photos: ['knits'],
  },
  {
    slug: 'futbolka-bazovaya-belaya',
    name: 'Футболка базовая белая',
    category: 'tshirts',
    priceRub: 1999,
    description: 'Плотный хлопок, круглый вырез, прямой крой.',
    colors: [{ name: 'Белый', code: '#ffffff' }],
    sizes: LETTER_SIZES,
    photos: ['white-tee'],
  },
  {
    slug: 'futbolka-bazovaya-chernaya',
    name: 'Футболка базовая чёрная',
    category: 'tshirts',
    priceRub: 2499,
    description: 'Чёрная футболка из плотного хлопка.',
    colors: [{ name: 'Чёрный', code: '#111111' }],
    sizes: LETTER_SIZES,
    photos: ['white-tee'],
  },
]
