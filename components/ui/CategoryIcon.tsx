'use client';

import {
  ArrowLeftRight,
  Baby,
  Banknote,
  Beer,
  Bike,
  BookOpen,
  Building2,
  Car,
  CarTaxiFront,
  Carrot,
  ChartLine,
  CircleEllipsis,
  Clapperboard,
  ClipboardPlus,
  Clock,
  Coffee,
  Cookie,
  CreditCard,
  CupSoda,
  Droplets,
  Dumbbell,
  EggFried,
  Flame,
  Fuel,
  Gamepad2,
  Gift,
  GraduationCap,
  HandHeart,
  HeartPulse,
  House,
  Landmark,
  Laptop,
  LaptopMinimal,
  Leaf,
  MonitorPlay,
  Music,
  PartyPopper,
  PawPrint,
  Pencil,
  Percent,
  PiggyBank,
  Pill,
  Plane,
  Refrigerator,
  ShieldCheck,
  Shirt,
  ShoppingBag,
  ShoppingBasket,
  Smile,
  Soup,
  Sparkles,
  Sprout,
  SquareParking,
  Stethoscope,
  Store,
  Tag,
  TrainFront,
  TramFront,
  TriangleAlert,
  Trophy,
  Tv,
  Utensils,
  Wifi,
  Wrench,
} from 'lucide-react';
import type { CSSProperties } from 'react';
import { categoryColor, categoryStyle, type CategoryStyleInput } from '@/lib/categoryStyle';
import { cn } from '@/lib/utils';

/** shared/design/categories.json 用到的每個圖示都要在這裡，測試會核對。 */
const ICONS = {
  'arrow-left-right': ArrowLeftRight,
  baby: Baby,
  banknote: Banknote,
  beer: Beer,
  bike: Bike,
  'book-open': BookOpen,
  'building-2': Building2,
  car: Car,
  'car-taxi-front': CarTaxiFront,
  carrot: Carrot,
  'chart-line': ChartLine,
  'circle-ellipsis': CircleEllipsis,
  clapperboard: Clapperboard,
  'clipboard-plus': ClipboardPlus,
  clock: Clock,
  coffee: Coffee,
  cookie: Cookie,
  'credit-card': CreditCard,
  'cup-soda': CupSoda,
  droplets: Droplets,
  dumbbell: Dumbbell,
  'egg-fried': EggFried,
  flame: Flame,
  fuel: Fuel,
  'gamepad-2': Gamepad2,
  gift: Gift,
  'graduation-cap': GraduationCap,
  'hand-heart': HandHeart,
  'heart-pulse': HeartPulse,
  house: House,
  landmark: Landmark,
  laptop: Laptop,
  'laptop-minimal': LaptopMinimal,
  leaf: Leaf,
  'monitor-play': MonitorPlay,
  music: Music,
  'party-popper': PartyPopper,
  'paw-print': PawPrint,
  pencil: Pencil,
  percent: Percent,
  'piggy-bank': PiggyBank,
  pill: Pill,
  plane: Plane,
  refrigerator: Refrigerator,
  'shield-check': ShieldCheck,
  shirt: Shirt,
  'shopping-bag': ShoppingBag,
  'shopping-basket': ShoppingBasket,
  smile: Smile,
  soup: Soup,
  sparkles: Sparkles,
  sprout: Sprout,
  'square-parking': SquareParking,
  stethoscope: Stethoscope,
  store: Store,
  tag: Tag,
  'train-front': TrainFront,
  'tram-front': TramFront,
  'triangle-alert': TriangleAlert,
  trophy: Trophy,
  tv: Tv,
  utensils: Utensils,
  wifi: Wifi,
  wrench: Wrench,
};

export interface CategoryIconProps extends CategoryStyleInput {
  /** md：清單（40px）；sm：表格或密集清單（32px）。 */
  size?: 'md' | 'sm';
  className?: string;
}

/** 分類的圖示方塊。圖示與顏色由名稱決定。旁邊一定要有分類名稱，圖示本身不會被報讀。 */
export function CategoryIcon({ size = 'md', className, ...category }: CategoryIconProps) {
  const { icon, tone } = categoryStyle(category);
  const Icon = ICONS[icon as keyof typeof ICONS] ?? Tag;
  return (
    <span
      aria-hidden="true"
      data-icon={icon}
      style={{ '--tone': categoryColor(tone) } as CSSProperties}
      className={cn(
        'grid shrink-0 place-items-center bg-[color-mix(in_srgb,var(--tone)_14%,var(--surface))] text-[var(--tone)]',
        size === 'md' ? 'size-10 rounded-control' : 'size-8 rounded-[0.625rem]',
        className,
      )}
    >
      <Icon strokeWidth={1.75} className={size === 'md' ? 'size-[1.375rem]' : 'size-[1.125rem]'} />
    </span>
  );
}
