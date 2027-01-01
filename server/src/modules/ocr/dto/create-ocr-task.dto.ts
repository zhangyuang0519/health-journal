import { Transform } from 'class-transformer';
import { ApiProperty } from '@nestjs/swagger';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsIn,
  IsInt,
  IsString,
  Matches,
} from 'class-validator';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

export class CreateOcrTaskDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @Transform(trimString)
  @IsString()
  @Matches(/^\d+$/, { message: 'member_id 必须是数字字符串' })
  member_id: string;

  @ApiProperty({
    type: [String],
    example: ['21'],
    description: '已上传完成的文件 id 列表（1~10 个）',
  })
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(10)
  @IsString({ each: true })
  @Matches(/^\d+$/, { each: true, message: 'file_ids 必须是数字字符串' })
  file_ids: string[];

  @ApiProperty({
    example: 1,
    enum: [1, 2],
    description: '期望的记录类型：1 体检报告 / 2 就诊记录',
  })
  @IsInt()
  @IsIn([1, 2])
  record_type: number;
}
