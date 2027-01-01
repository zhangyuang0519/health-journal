import { Transform } from 'class-transformer';
import { ApiProperty } from '@nestjs/swagger';
import { IsString, Length, Matches } from 'class-validator';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

export class CompleteUploadDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @Transform(trimString)
  @IsString()
  @Matches(/^\d+$/, { message: 'member_id 必须是数字字符串' })
  member_id: string;

  @ApiProperty({
    example: 'uploads/3/12/0f7e...c1.pdf',
    description: '上传凭证返回的 ossKey',
  })
  @Transform(trimString)
  @IsString()
  @Length(10, 255)
  oss_key: string;
}
